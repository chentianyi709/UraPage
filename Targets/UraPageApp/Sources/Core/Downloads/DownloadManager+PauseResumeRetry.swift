import Foundation

// MARK: - 暂停 / 继续 / 重试

extension DownloadManager {
    /// 暂停一个作品：停止该作品的封面和章节传输，保留已下载资产。
    ///
    /// 先落库再停任务：写库失败时保持原调度并抛给页面，不留下「库仍在下载、运行时已暂停」的
    /// 半状态；写库成功后即使任务刚好完成，最终状态写入也会因 jobID 已清空而被拒绝。
    func pause(_ comic: ComicIdentity) async throws {
        guard removalGate.allowsWork(comic) else { return }

        do {
            try await persistence().pauseWork(for: comic)
        } catch {
            AppLogger.error(
                "下载暂停写入失败，source=\(comic.sourceID.rawValue)，errorType=\(String(reflecting: type(of: error)))",
                category: "App.Download",
            )
            throw error
        }

        runRegistry.insertPause(comic)
        runRegistry.removePending(comic)
        runRegistry.stopControl(comic)
        if var runtime = runRegistry.runtime(comic) {
            for index in runtime.chapters.indices where runtime.chapters[index].state.canPause {
                runtime.chapters[index].state = .paused
            }
            if runtime.coverState.canPause {
                runtime.coverState = .paused
            }
            runRegistry.setRuntime(runtime, for: comic)
        }
        publishStructural(progress: runRegistry.runtime(comic).map(makeSummary(from:)))

        await stopTransfers(for: comic)
        AppLogger.info(
            "下载已暂停，source=\(comic.sourceID.rawValue)，comic=\(comic.comicID)",
            category: "App.Download",
        )
    }

    /// 继续一个作品：把暂停章节重新排队，并恢复缺失封面与章节的调度。
    func resume(_ comic: ComicIdentity) async throws {
        guard removalGate.allowsWork(comic) else { return }

        do {
            try await requeueAfterResume(comic, includeFailed: false)
        } catch {
            AppLogger.error(
                "下载继续写入失败，source=\(comic.sourceID.rawValue)，errorType=\(String(reflecting: type(of: error)))",
                category: "App.Download",
            )
            throw error
        }
        runRegistry.removePause(comic)
        publishStructural()
        await startCoverTransfer(comic)
        await requestRun(comic, insertAtFront: true)
        AppLogger.info(
            "下载已继续，source=\(comic.sourceID.rawValue)，comic=\(comic.comicID)",
            category: "App.Download",
        )
    }

    /// 重试一个作品：把暂停与失败章节重新排队，并重试未保存的封面。
    func retry(_ comic: ComicIdentity) async throws {
        guard removalGate.allowsWork(comic) else { return }

        do {
            try await requeueAfterResume(comic, includeFailed: true)
        } catch {
            AppLogger.error(
                "下载重试写入失败，source=\(comic.sourceID.rawValue)，errorType=\(String(reflecting: type(of: error)))",
                category: "App.Download",
            )
            throw error
        }
        runRegistry.removePause(comic)
        publishStructural()
        await startCoverTransfer(comic)
        await requestRun(comic, insertAtFront: true)
        AppLogger.info(
            "下载已重试，source=\(comic.sourceID.rawValue)，comic=\(comic.comicID)",
            category: "App.Download",
        )
    }

    /// 继续／重试前的写库：先把无活动 run 时残留的 «下载中» 归一化为排队，再重排暂停／失败行。
    ///
    /// 上一次暂停或章节收尾的写库失败会留下无主 `downloading` 行；`requeueWork` 只处理
    /// paused／failed，因此这里必须先自愈，否则「继续」不会重新调度该作品。
    private func requeueAfterResume(_ comic: ComicIdentity, includeFailed: Bool) async throws {
        if !runRegistry.hasActiveRun(comic), !runRegistry.isStarting(comic) {
            try await persistence().requeueDownloadingChapters(for: comic)
        }

        try await persistence().requeueWork(for: comic, includeFailed: includeFailed)
    }
}
