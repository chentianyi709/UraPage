import Foundation

// MARK: - 调度与生命周期

extension DownloadManager {
    /// 请求运行一个作品。
    ///
    /// - Parameter insertAtFront: 继续／重试时为 `true`，重新入队会插到等待队列最前；
    ///   新下载使用默认 `false`，追加到队列末尾。
    ///
    /// 队列顺序只对当前进程有效：冷启动恢复按作品 `addedAt` 重新入队，不保留插队首的优先级。
    func requestRun(_ comic: ComicIdentity, insertAtFront: Bool = false) async {
        guard removalGate.allowsWork(comic), !runRegistry.isHostRestarting(comic) else { return }

        // 自愈：无活动 run 时仍处于「下载中」的行只可能来自一次失败的写库（暂停／章节收尾），
        // 归一化为排队后再调度，否则本作品会因找不到 queued 章节而永久停在下载中。
        if !runRegistry.hasActiveRun(comic), !runRegistry.isStarting(comic) {
            do {
                try await persistence().requeueDownloadingChapters(for: comic)
            } catch {
                AppLogger.error(
                    "下载启动前归一化残留状态失败，source=\(comic.sourceID.rawValue)，errorType=\(String(reflecting: type(of: error)))",
                    category: "App.Download",
                )
            }
        }

        if runRegistry.hasActiveRun(comic) || runRegistry.isStarting(comic) {
            // 已有任务在跑或在启动：登记待运行，等当前任务收尾后由 pump 接力（用于暂停后继续等场景）。
            if !runRegistry.isPaused(comic) {
                enqueuePending(comic, insertAtFront: insertAtFront)
            }
            return
        }
        guard !runRegistry.isPaused(comic) else { return }

        if reserveStarting(comic) {
            await beginRun(comic)
        } else {
            enqueuePending(comic, insertAtFront: insertAtFront)
        }
    }

    /// 登记等待队列：新下载追加到末尾，继续／重试插到最前；已在队里时不重复。
    private func enqueuePending(_ comic: ComicIdentity, insertAtFront: Bool) {
        if insertAtFront {
            runRegistry.insertPendingFront(comic)
        } else if !runRegistry.pendingRuns.contains(comic) {
            runRegistry.appendPending(comic)
        }
    }

    func pump() async {
        var index = 0
        while index < runRegistry.pendingRuns.count {
            let comic = runRegistry.pendingRuns[index]
            if reserveStarting(comic) {
                runRegistry.removePending(at: index)
                await beginRun(comic)
            } else {
                index += 1
            }
        }
    }

    /// 占用一个启动名额并登记启动；名额已满或当前状态不允许时返回 `false`。
    ///
    /// 只在 actor 内同步执行：名额判定与 `startingWorks` 登记之间没有挂起点，
    /// 并发的 `requestRun`／`pump` 不会因为运行计数尚未递增而一起越过上限。
    /// 成功后由 `beginRun` 接手异步准备，它的 `defer` 统一归还登记。
    private func reserveStarting(_ comic: ComicIdentity) -> Bool {
        guard !runRegistry.hasActiveRun(comic), !runRegistry.isStarting(comic),
              !runRegistry.isPaused(comic), !runRegistry.isHostRestarting(comic),
              removalGate.allowsWork(comic)
        else { return false }

        let sourceID = comic.sourceID
        let startingCount = runRegistry.startingCount(for: sourceID)
        guard runRegistry.activeCount(for: sourceID) + startingCount < workLimitPerSource else {
            return false
        }

        runRegistry.insertStarting(comic)
        return true
    }

    private func beginRun(_ comic: ComicIdentity) async {
        // 名额已由 `reserveStarting` 同步登记；只允许本文件的 requestRun／pump 调用。
        guard runRegistry.isStarting(comic) else { return }

        defer {
            runRegistry.removeStarting(comic)
            for waiter in runRegistry.takeStartingWaiters(for: comic) {
                waiter.resume()
            }
            // 启动被暂停／删除／读库失败中止时没有 active run，必须补一条变更事件；
            // 否则屏幕常亮控制器收到不到「启动结束」，会一直保持在开启状态。
            if !runRegistry.hasActiveRun(comic) {
                publishStructural()
            }
        }

        let display: DownloadWorkDisplay?
        let records: [ChapterDownloadRecord]
        do {
            let persistence = try await persistence()
            display = try await persistence.workDisplay(for: comic)
            records = try await persistence.chapterRecords(for: comic)
        } catch {
            AppLogger.error(
                "下载任务启动时读取作品记录失败，source=\(comic.sourceID.rawValue)，errorType=\(String(reflecting: type(of: error)))",
                category: "App.Download",
            )
            return
        }
        guard !runRegistry.isPaused(comic), removalGate.allowsWork(comic) else { return }
        guard let display else {
            AppLogger.error("下载任务缺少作品快照，source=\(comic.sourceID.rawValue)", category: "App.Download")
            return
        }

        let chapters = records.map {
            ChapterRuntime(
                identity: $0.identity,
                state: $0.state,
                totalUnitCount: nil,
                completedUnitCount: 0,
            )
        }
        // 作品运行只负责章节；封面由独立封面任务处理，不在此等待也不占本运行的名额。
        guard chapters.contains(where: { $0.state == .queued }) else {
            return
        }

        runRegistry.setControl(RunControl(), for: comic)
        let runtime = WorkRuntime(
            comic: comic,
            title: display.title,
            authors: display.authors,
            cover: display.cover,
            coverState: display.coverState,
            chapters: chapters,
            chapterCount: records.count,
            completedChapterCount: records.filter { $0.state == .completed }.count,
        )
        runRegistry.setRuntime(runtime, for: comic)
        runRegistry.incrementActiveCount(for: comic.sourceID)

        let token = UUID()
        let task = Task {
            await self.downloadAll(comic)
            await self.finishRun(comic, token: token)
        }
        runRegistry.setActiveRun(RunState(token: token, task: task), for: comic)
        publishStructural(progress: makeSummary(from: runtime))
    }

    private func finishRun(_ comic: ComicIdentity, token: UUID) async {
        guard let state = runRegistry.activeRun(comic), state.token == token else { return }

        // 收尾事件携带该作品最后一次快照，避免完成态被后续其它作品的事件覆盖而丢失。
        let summary = runRegistry.runtime(comic).map(makeSummary(from:))
        runRegistry.removeActiveRun(comic)
        runRegistry.removeRuntime(comic)
        runRegistry.removeControl(comic)
        runRegistry.decrementActiveCount(for: comic.sourceID)
        publishStructural(progress: summary)
        await pump()
    }

    /// 当前运行是否已被要求停止（用户暂停或 Host 重启）；两种停止原因都让协作循环尽快退出。
    func isRunStopped(_ comic: ComicIdentity) -> Bool {
        runRegistry.isControlStopped(comic)
    }

    /// 等待一个启动中的作品完成启动流程；删除／清空在暂停落库前调用，避免启动登记在删除之后。
    func waitForStartingWork(_ comic: ComicIdentity) async {
        guard runRegistry.isStarting(comic) else { return }

        await withCheckedContinuation { continuation in
            runRegistry.appendStartingWaiter(continuation, for: comic)
        }
    }
}

// MARK: - 传输停止

extension DownloadManager {
    /// 停止某作品的封面与章节任务并等待退出；不改记录与运行时状态。
    ///
    /// 暂停、删除与 Host 重启都需要「先停任务再改状态」；封面任务与章节任务相互独立，
    /// 先取消封面避免旧结果写回，再取消章节运行。
    func stopTransfers(for comic: ComicIdentity) async {
        runRegistry.stopControl(comic)
        if let coverRun = runRegistry.removeCoverRun(comic) {
            coverRun.task.cancel()
            await coverRun.task.value
            publishStructural()
        }
        if let task = runRegistry.activeTask(for: comic) {
            task.cancel()
            await task.value
        }
    }

    /// 停止全部在途封面与章节任务并等待退出；清空下载与清理存储共用。
    func stopAllTransfers() async {
        runRegistry.stopAllControls()
        let coverTasks = runRegistry.coverRunTasks()
        let runTasks = runRegistry.activeTasks()
        runRegistry.clearCoverRuns()
        coverTasks.forEach { $0.cancel() }
        runTasks.forEach { $0.cancel() }
        for task in coverTasks {
            await task.value
        }
        for task in runTasks {
            await task.value
        }
    }
}

// MARK: - 失败恢复

extension DownloadManager {
    /// 失败回滚后恢复调度：重排未完成章节、按需重试封面、广播并重新请求运行。
    ///
    /// 删除失败与同构回滚路径共用；调用方负责先解除会阻止 `requestRun` 的锁（如 `removingWorks`）。
    func requeueAndRequestRun(_ comic: ComicIdentity, includeCover: Bool) async {
        runRegistry.removePause(comic)
        do {
            try await persistence().requeueWork(for: comic, includeFailed: false)
        } catch {
            AppLogger.error(
                "失败恢复重排写入失败，source=\(comic.sourceID.rawValue)，errorType=\(String(reflecting: type(of: error)))",
                category: "App.Download",
            )
        }
        if includeCover {
            await startCoverTransfer(comic)
        }
        publishStructural()
        await requestRun(comic)
    }
}
