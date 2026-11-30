import Foundation

// MARK: - 单作品删除

/// 删除下载时的调度冲突；页面据此区分「正在删除」与普通失败。
enum DownloadRemovalError: Error, Equatable, Sendable {
    /// 同一作品或全部下载已有删除／清空操作在处理中。
    case operationInProgress

    /// 该作品还有入队写入未收尾，暂不能删除。
    case enqueueInProgress

    /// 该作品正在登记离线阅读／导出 lease，暂不能删除。
    case leaseInProgress

    /// 删除前无法把在途任务稳定落为暂停状态，已放弃本次删除。
    case failedToStopTasks

    /// 删除入口的提示文案。
    var message: String {
        switch self {
        case .operationInProgress:
            "正在删除，请稍后重试"

        case .enqueueInProgress:
            "正在加入下载队列，请稍后重试"

        case .leaseInProgress:
            "有作品正在打开或导出，请稍后重试"

        case .failedToStopTasks:
            "无法停止下载任务，请稍后重试"
        }
    }
}

extension DownloadManager {
    /// 删除一个作品的下载：停止在途封面／章节任务，删除全部记录，再尽力删除资产目录。
    ///
    /// 记录删除成功即视为删除完成；资产目录删除失败只会留下无入口的孤儿文件，由
    /// 「清理其他数据」回收，不再把记录恢复成指向缺失资产的 `completed` 状态。
    /// 删除前先阻断新的启动、等待已进入的启动收尾，再把在途状态落为暂停；记录删除失败时
    /// 恢复进入前的调度状态。资产 lease（离线阅读／导出）在停止任务前后各预检一次。
    func remove(_ comic: ComicIdentity) async throws {
        switch removalGate.beginRemove(comic) {
        case .started: break
        case .enqueuingInProgress: throw DownloadRemovalError.enqueueInProgress
        case .leaseInProgress: throw DownloadRemovalError.leaseInProgress
        case .operationInProgress: throw DownloadRemovalError.operationInProgress
        }
        defer { removalGate.endRemove(comic) }

        guard await !assetStore.hasAssetLease(for: comic) else {
            throw DownloadAssetError.assetLeased
        }

        let wasPaused = runRegistry.isPaused(comic)
        let wasPending = runRegistry.pendingRuns.contains(comic)
        let wasStarting = runRegistry.isStarting(comic)

        // 从调度中摘除：排队项移除；暂停意图挡住在途启动，并让协作循环尽快停止。
        runRegistry.removePending(comic)
        runRegistry.insertPause(comic)

        // 先等已经通过入口检查的启动流程收尾；解除删除门禁后不会再有新的启动。
        await waitForStartingWork(comic)
        let hadActiveTransfers = runRegistry.hasCoverRun(comic)
            || runRegistry.hasActiveRun(comic)
            || wasStarting
        let resumeState = RemovalResumeState(
            wasPaused: wasPaused,
            wasPending: wasPending,
            wasStarting: wasStarting,
            hadActiveTransfers: hadActiveTransfers,
        )

        if hadActiveTransfers {
            // 与暂停一致：先把进行中／排队行落为「已暂停」（被取消的任务自身不写状态）。
            do {
                try await persistence().pauseWork(for: comic)
            } catch {
                AppLogger.error(
                    "下载删除前停止任务写入失败，source=\(comic.sourceID.rawValue)，errorType=\(String(reflecting: type(of: error)))",
                    category: "App.Download",
                )
                await restoreAfterFailedRemoval(comic, state: resumeState)
                throw DownloadRemovalError.failedToStopTasks
            }
        }

        // 暂停落库成功后再取消任务，避免任务在删除失败恢复前把状态改回下载中。
        await stopTransfers(for: comic)

        // 停止任务期间可能刚登记新 lease（例如导出开始）；记录删除前再确认一次。
        guard await !assetStore.hasAssetLease(for: comic) else {
            await restoreAfterFailedRemoval(comic, state: resumeState)
            throw DownloadAssetError.assetLeased
        }

        do {
            try await persistence().removeWork(for: comic)
        } catch {
            await restoreAfterFailedRemoval(comic, state: resumeState)
            throw error
        }

        // 记录已删：资产删除失败只留下孤儿目录，不恢复记录，也不把删除判为失败。
        do {
            try await assetStore.removeComicDirectory(
                sourceID: comic.sourceID.rawValue,
                comicID: comic.comicID,
            )
        } catch {
            AppLogger.warning(
                "下载记录已删除，但资产目录删除失败，source=\(comic.sourceID.rawValue)，errorType=\(String(reflecting: type(of: error)))",
                category: "App.Download",
            )
        }

        discardRuntimeState(for: comic)
        runRegistry.removePause(comic)
        publishMembershipChange()
        AppLogger.info(
            "下载已删除，source=\(comic.sourceID.rawValue)，comic=\(comic.comicID)",
            category: "App.Download",
        )
    }

    /// 删除失败后恢复单个作品；记录与资产都保持进入前的状态，只需恢复被摘除的调度。
    ///
    /// 先释放删除锁：`requestRun` 会拒绝仍在删除门禁中的作品，若先恢复调度则不会生效。
    private func restoreAfterFailedRemoval(
        _ comic: ComicIdentity,
        state: RemovalResumeState,
    ) async {
        removalGate.endRemove(comic)
        guard removalGate.beginRestore(comic) else { return }

        defer { removalGate.endRestore(comic) }
        guard !state.wasPaused else { return }
        guard state.hadActiveTransfers || state.wasPending || state.wasStarting else { return }

        // 删除未生效：把取消过的任务放回调度，与「继续」同一路径（含封面重试与广播）。
        await requeueAndRequestRun(comic, includeCover: state.hadActiveTransfers)
    }

    /// 删除成功后清掉该作品可能残留的运行时登记；正常收尾已清理时为空操作。
    private func discardRuntimeState(for comic: ComicIdentity) {
        if runRegistry.removeActiveRun(comic) {
            runRegistry.decrementActiveCount(for: comic.sourceID)
        }
        runRegistry.removeRuntime(comic)
        runRegistry.removeControl(comic)
        runRegistry.removeCoverRun(comic)
    }
}

/// 单作品删除进入前的调度状态；三处失败回滚共用同一份入参，避免重复拼参数。
private struct RemovalResumeState {
    let wasPaused: Bool
    let wasPending: Bool
    let wasStarting: Bool
    let hadActiveTransfers: Bool
}
