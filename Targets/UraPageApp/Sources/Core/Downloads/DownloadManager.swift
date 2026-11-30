import Foundation

/// 下载调度 owner：队列、并发名额、暂停／继续／重试、进度与变更广播。
///
/// 只做短事务与网络编排，不在本 actor 内做文件扫描或图片编码；正式资产由 `DownloadAssetStore` 管理，
/// 记录由 `DownloadPersistence` 管理，章节页传输由 `PageTransferCoordinator` 管理。同一作品同时只有
/// 一个调度任务；单来源同时下载的作品数受 `workLimitPerSource` 限制，单作品内的页面处理并发受
/// `pageConcurrencyPerWork` 限制，两者的乘积再由 `pageBudget` 的全局名额压住。所有网络传输都由前台任务发起。
///
/// 具体职责按扩展拆分：调度、章节下载、页下载、删除、Host 切换、暂停／继续／重试、
/// 读取、进度投影、页传输与变更广播分别在同目录的 `DownloadManager+*.swift`。
actor DownloadManager {
    nonisolated let catalog: SourceRuntimeCatalog
    nonisolated let assetStore: DownloadAssetStore
    nonisolated let browsingImageCache: any BrowsingImageCacheReading

    /// 章节页传输 owner；Reader 与作品下载共用同一缓存优先前台下载器。
    let transfers: PageTransferCoordinator

    /// 全部作品共享的在途页任务名额；只约束作品下载，Reader 预加载不经过这里。
    let pageBudget: DownloadPageBudget

    /// 单来源同时下载的作品上限；用户可在通用设置调整，调度时读当前值。
    private(set) var workLimitPerSource: Int

    /// 单作品内页面处理并发上限（每页解扰／编码／写盘任务组的名额）；下一批页生效。
    private(set) var pageConcurrencyPerWork: Int

    /// 下载记录列表页大小；列表刷新的「至少一页」与触底续载都以它为准，页大小只在这里定义。
    nonisolated static let summariesPageSize = 30

    private let persistenceLoader = PersistenceLoader { try await DownloadPersistence.makeDefault() }

    /// 入队 / 删除 / 清空 / 存储清理的互斥门。
    var removalGate = RemovalGate()

    /// 运行态登记（暂停/排队/启动名额/运行句柄/计数等分批迁入）。
    var runRegistry = RunRegistry()
    /// 每个来源的 Host 事件订阅任务；进程生命周期内常驻。
    var hostObservationTasks: [Task<Void, Never>] = []
    var changeContinuations: [UUID: AsyncStream<DownloadChange>.Continuation] = [:]
    /// 结构版本；只在作品集合或作品／章节状态变化时递增，随每条事件下发。
    var structuralRevision: UInt64 = 0

    init(
        catalog: SourceRuntimeCatalog,
        assetStore: DownloadAssetStore,
        browsingImageCache: any BrowsingImageCacheReading,
        cacheReading: any ChapterImageCacheReading,
        workLimitPerSource: Int,
        pageConcurrencyPerWork: Int,
    ) {
        self.catalog = catalog
        self.assetStore = assetStore
        self.browsingImageCache = browsingImageCache
        self.workLimitPerSource = workLimitPerSource
        self.pageConcurrencyPerWork = pageConcurrencyPerWork
        transfers = PageTransferCoordinator(cacheReading: cacheReading)
        pageBudget = DownloadPageBudget(limit: AppConfiguration.Downloads.maximumInFlightPageTasks)
    }

    // MARK: - 并发上限

    /// 应用用户在通用设置里选择的并发上限。
    ///
    /// 作品上限提高后立刻补位排队作品；降低不打断在跑作品，只影响后续调度。
    /// 页并发由 `downloadPages` 在下一批取当前值，在途页不被中断。
    func applyConcurrencyLimits(workLimitPerSource: Int, pageConcurrencyPerWork: Int) async {
        self.workLimitPerSource = workLimitPerSource
        self.pageConcurrencyPerWork = pageConcurrencyPerWork
        await pump()
    }

    // MARK: - 入队与生命周期

    /// 把详情页选中的章节加入下载队列；已完成的章节不重复下载。
    ///
    /// 返回是否写入成功；持久化失败只记录日志、不启动调度，调用方据此决定是否提示成功。
    @discardableResult
    func enqueue(_ requests: [DownloadChapterRequest]) async -> Bool {
        guard !requests.isEmpty else { return true }

        // 清除全部下载或清理下载存储期间不接受新章节；正在删除的作品整单拒绝
        // （部分成功会让调用方误以为全部章节都已入队）。入队事务登记在门禁内，
        // 写库期间删除／清空看到后拒绝并发操作，重叠入队按次数计数。
        let acceptedComics = Set(requests.map(\.identity.comic))
        guard removalGate.beginEnqueue(acceptedComics) else { return false }

        defer { removalGate.endEnqueue(acceptedComics) }

        do {
            try await persistence().upsert(requests: requests, now: Date())
        } catch {
            AppLogger.error(
                "下载入队写入失败，errorType=\(String(reflecting: type(of: error)))",
                category: "App.Download",
            )
            return false
        }
        publishMembershipChange()
        AppLogger.info(
            "下载入队完成，作品=\(acceptedComics.count)，章节=\(requests.count)",
            category: "App.Download",
        )
        for comic in acceptedComics {
            // 入队追加了章节行；已有运行时（或正在启动）的作品把计数缓存对齐到新投影。
            await refreshRuntimeCounts(for: comic)
            // 封面与作品调度无关：点击下载即立即开始处理，不等作品名额。
            await startCoverTransfer(comic)
            await requestRun(comic)
        }
        return true
    }

    /// 启动时把上次遗留的 downloading 章节与封面回退为排队，并在 App 下次运行时重新从前台调度。
    func reconcileAfterLaunch() async {
        do {
            try await persistence().recoverInterrupted()
        } catch {
            AppLogger.error(
                "下载启动对账失败，errorType=\(String(reflecting: type(of: error)))",
                category: "App.Download",
            )
            return
        }

        var resumedComics: [ComicIdentity] = []
        do {
            resumedComics = try await persistence().pendingWorkIdentities()
        } catch {
            AppLogger.error(
                "下载任务恢复列表读取失败，errorType=\(String(reflecting: type(of: error)))",
                category: "App.Download",
            )
        }
        do {
            for transfer in try await persistence().pendingCoverTransfers() {
                // 封面与作品调度无关：恢复时同样立即开始处理。
                await startCoverTransfer(transfer.identity)
            }
        } catch {
            AppLogger.error(
                "下载封面启动恢复失败，errorType=\(String(reflecting: type(of: error)))",
                category: "App.Download",
            )
        }

        for comic in resumedComics {
            await requestRun(comic)
        }
    }

    // MARK: - 辅助

    func persistence() async throws -> DownloadPersistence {
        try await persistenceLoader.value()
    }

    // MARK: - 入队 / 删除 / 清空门禁

    /// 入队、删除、清空与存储清理的互斥门。
    ///
    /// 这四个状态会互相阻塞：删除/清空期间拒绝新入队，入队未收尾时拒绝删除/清空；
    /// 扩展文件只调用本类型的方法，不再各自组合集合判断。
    struct RemovalGate {
        /// 开始删除一个作品的结果；`Removal` 据此给出区分文案。
        enum RemoveStart {
            case started
            case enqueuingInProgress
            case leaseInProgress
            case operationInProgress
        }

        private var removing: Set<ComicIdentity> = []
        private var enqueuing: [ComicIdentity: Int] = [:]
        private var acquiringLeases: [ComicIdentity: Int] = [:]
        private var restoring: Set<ComicIdentity> = []
        private var isRemovingAll = false
        private var isCleaningStorage = false
        private var isRestoringAll = false

        /// 开始一次入队事务：清空/清理/整体恢复期间、或混入正在删除/恢复的作品时整单拒绝。
        mutating func beginEnqueue(_ comics: Set<ComicIdentity>) -> Bool {
            guard !isRemovingAll, !isCleaningStorage, !isRestoringAll else { return false }
            guard comics.isDisjoint(with: restoring) else { return false }
            guard comics.allSatisfy({ !removing.contains($0) }) else { return false }

            for comic in comics {
                enqueuing[comic, default: 0] += 1
            }
            return true
        }

        /// 入队事务收尾；重叠入队按次数递减。
        mutating func endEnqueue(_ comics: Set<ComicIdentity>) {
            for comic in comics {
                guard let remaining = enqueuing[comic] else { continue }

                if remaining <= 1 {
                    enqueuing[comic] = nil
                } else {
                    enqueuing[comic] = remaining - 1
                }
            }
        }

        /// 正在入队的作品身份快照；清理判定必须在第一个 `await` 之前取。
        var enqueuingAssetIdentities: [DownloadAssetIdentity] {
            enqueuing.keys.map {
                DownloadAssetIdentity(sourceID: $0.sourceID.rawValue, comicID: $0.comicID)
            }
        }

        /// 开始登记资产 lease（离线阅读／导出）；删除必须等登记完成后再看实际 lease。
        ///
        /// 登记与 `assetStore.acquireAssetLease` 之间没有挂起点地占用一个计数，
        /// 删除入口据此拒绝，避免「检查无 lease → 别处登记 lease → 删除记录」的竞态。
        mutating func beginAssetLease(_ comic: ComicIdentity) -> Bool {
            guard !isRemovingAll, !isRestoringAll, !removing.contains(comic) else {
                return false
            }

            acquiringLeases[comic, default: 0] += 1
            return true
        }

        mutating func endAssetLease(_ comic: ComicIdentity) {
            guard let count = acquiringLeases[comic] else { return }

            if count <= 1 {
                acquiringLeases[comic] = nil
            } else {
                acquiringLeases[comic] = count - 1
            }
        }

        /// 开始删除一个作品；已在删除/清空、正在登记 lease 或正在恢复时返回相应冲突。
        mutating func beginRemove(_ comic: ComicIdentity) -> RemoveStart {
            guard !isRemovingAll, !isRestoringAll, !restoring.contains(comic) else {
                return .operationInProgress
            }
            guard enqueuing[comic] == nil else { return .enqueuingInProgress }
            guard acquiringLeases[comic] == nil else { return .leaseInProgress }
            guard !removing.contains(comic) else { return .operationInProgress }

            removing.insert(comic)
            return .started
        }

        mutating func endRemove(_ comic: ComicIdentity) {
            removing.remove(comic)
        }

        /// 开始清除全部下载：其它门禁状态全空时才成功。
        mutating func beginRemoveAll() -> Bool {
            guard !isRemovingAll, !isCleaningStorage, !isRestoringAll,
                  removing.isEmpty, enqueuing.isEmpty,
                  acquiringLeases.isEmpty, restoring.isEmpty
            else { return false }

            isRemovingAll = true
            return true
        }

        /// 删除失败后进入恢复屏障；恢复期间拒绝新的删除/清空，避免早释放门禁并发重入。
        mutating func beginRestore(_ comic: ComicIdentity) -> Bool {
            guard !isRemovingAll, !isRestoringAll, !removing.contains(comic) else {
                return false
            }

            restoring.insert(comic)
            return true
        }

        mutating func endRestore(_ comic: ComicIdentity) {
            restoring.remove(comic)
        }

        mutating func beginRestoreAll() -> Bool {
            guard !isRemovingAll, !isRestoringAll, restoring.isEmpty else { return false }

            isRestoringAll = true
            return true
        }

        mutating func endRestoreAll() {
            isRestoringAll = false
        }

        mutating func endRemoveAll() {
            isRemovingAll = false
        }

        /// 开始删除无法读取记录 / 孤立资产：清空或另一项清理进行中时拒绝。
        mutating func beginStorageCleanup() -> Bool {
            guard !isRemovingAll, !isCleaningStorage, !isRestoringAll, restoring.isEmpty else {
                return false
            }

            isCleaningStorage = true
            return true
        }

        mutating func endStorageCleanup() {
            isCleaningStorage = false
        }

        /// 暂停／继续／重试／请求运行可用：不处于清空，且该作品不被删除。
        func allowsWork(_ comic: ComicIdentity) -> Bool {
            !isRemovingAll && !removing.contains(comic)
        }

        func isRemoving(_ comic: ComicIdentity) -> Bool {
            removing.contains(comic)
        }

        /// 清空期间拒绝启动。
        var blocksRunStart: Bool {
            isRemovingAll
        }

        /// 只读查询（孤立资产统计）可用：不在清空或存储清理中。
        var canStartStorageQuery: Bool {
            !isRemovingAll && !isCleaningStorage
        }
    }

    // MARK: - 运行态登记

    /// 调度运行态登记：暂停意图、排队、启动名额、运行句柄与计数。
    ///
    /// 字段私有、方法 internal；扩展只通过语义方法读写，避免各入口自行组合集合判断。
    /// 本批先迁入暂停意图，其余字段按 `下载调度状态收敛方案.md` §4 分批迁入。
    struct RunRegistry {
        /// 用户暂停意图；暂停时插入，继续／重试时移除。用于阻止被暂停的作品被重新调度。
        private(set) var pausedWorks: Set<ComicIdentity> = []

        func isPaused(_ comic: ComicIdentity) -> Bool {
            pausedWorks.contains(comic)
        }

        mutating func insertPause(_ comic: ComicIdentity) {
            pausedWorks.insert(comic)
        }

        mutating func insertPauses(_ comics: Set<ComicIdentity>) {
            pausedWorks.formUnion(comics)
        }

        mutating func removePause(_ comic: ComicIdentity) {
            pausedWorks.remove(comic)
        }

        mutating func clearPause() {
            pausedWorks.removeAll()
        }

        mutating func replacePaused(with comics: Set<ComicIdentity>) {
            pausedWorks = comics
        }

        var pausedComics: Set<ComicIdentity> {
            pausedWorks
        }

        // MARK: 排队

        private(set) var pendingRuns: [ComicIdentity] = []

        mutating func appendPending(_ comic: ComicIdentity) {
            pendingRuns.append(comic)
        }

        /// 插到等待队列最前（暂停后继续／失败重试）：下一次 `pump` 优先开始该作品。
        mutating func insertPendingFront(_ comic: ComicIdentity) {
            pendingRuns.removeAll { $0 == comic }
            pendingRuns.insert(comic, at: 0)
        }

        mutating func removePending(_ comic: ComicIdentity) {
            pendingRuns.removeAll { $0 == comic }
        }

        mutating func removePending(at index: Int) {
            pendingRuns.remove(at: index)
        }

        mutating func clearPending() {
            pendingRuns.removeAll()
        }

        // MARK: 启动登记与等待

        private(set) var startingWorks: Set<ComicIdentity> = []
        private var startingWaiters: [ComicIdentity: [CheckedContinuation<Void, Never>]] = [:]

        func isStarting(_ comic: ComicIdentity) -> Bool {
            startingWorks.contains(comic)
        }

        /// 该来源正在启动（尚未登记 active）的作品数；名额判定用。
        func startingCount(for sourceID: ComicSourceID) -> Int {
            startingWorks.filter { $0.sourceID == sourceID }.count
        }

        /// 清空时逐个等待启动收尾用；返回任意一个正在启动的作品。
        func firstStarting() -> ComicIdentity? {
            startingWorks.first
        }

        mutating func insertStarting(_ comic: ComicIdentity) {
            startingWorks.insert(comic)
        }

        mutating func removeStarting(_ comic: ComicIdentity) {
            startingWorks.remove(comic)
        }

        mutating func appendStartingWaiter(
            _ continuation: CheckedContinuation<Void, Never>,
            for comic: ComicIdentity,
        ) {
            startingWaiters[comic, default: []].append(continuation)
        }

        /// 取出并清空某作品的启动等待者；调用方负责 resume。
        mutating func takeStartingWaiters(
            for comic: ComicIdentity,
        ) -> [CheckedContinuation<Void, Never>] {
            startingWaiters.removeValue(forKey: comic) ?? []
        }

        // MARK: 运行句柄

        private var runControls: [ComicIdentity: RunControl] = [:]

        func control(_ comic: ComicIdentity) -> RunControl? {
            runControls[comic]
        }

        func isControlStopped(_ comic: ComicIdentity) -> Bool {
            runControls[comic]?.isStopped ?? false
        }

        mutating func setControl(_ control: RunControl, for comic: ComicIdentity) {
            runControls[comic] = control
        }

        mutating func removeControl(_ comic: ComicIdentity) {
            runControls[comic] = nil
        }

        mutating func clearControls() {
            runControls.removeAll()
        }

        mutating func stopControl(_ comic: ComicIdentity) {
            runControls[comic]?.stop()
        }

        mutating func stopAllControls() {
            for control in runControls.values {
                control.stop()
            }
        }

        // MARK: 运行登记

        private var activeRuns: [ComicIdentity: RunState] = [:]

        func activeRun(_ comic: ComicIdentity) -> RunState? {
            activeRuns[comic]
        }

        func hasActiveRun(_ comic: ComicIdentity) -> Bool {
            activeRuns[comic] != nil
        }

        func activeTask(for comic: ComicIdentity) -> Task<Void, Never>? {
            activeRuns[comic]?.task
        }

        func activeTasks() -> [Task<Void, Never>] {
            activeRuns.values.map(\.task)
        }

        var activeComicIDs: Set<ComicIdentity> {
            Set(activeRuns.keys)
        }

        mutating func setActiveRun(_ run: RunState, for comic: ComicIdentity) {
            activeRuns[comic] = run
        }

        @discardableResult
        mutating func removeActiveRun(_ comic: ComicIdentity) -> Bool {
            activeRuns.removeValue(forKey: comic) != nil
        }

        mutating func clearActiveRuns() {
            activeRuns.removeAll()
        }

        // MARK: 每来源运行计数

        private var activeCounts: [ComicSourceID: Int] = [:]

        func activeCount(for sourceID: ComicSourceID) -> Int {
            activeCounts[sourceID] ?? 0
        }

        mutating func incrementActiveCount(for sourceID: ComicSourceID) {
            activeCounts[sourceID, default: 0] += 1
        }

        mutating func decrementActiveCount(for sourceID: ComicSourceID) {
            activeCounts[sourceID] = max(activeCount(for: sourceID) - 1, 0)
        }

        mutating func clearActiveCounts() {
            activeCounts.removeAll()
        }

        // MARK: 运行时快照与封面任务

        private var runtimes: [ComicIdentity: WorkRuntime] = [:]

        func runtime(_ comic: ComicIdentity) -> WorkRuntime? {
            runtimes[comic]
        }

        mutating func setRuntime(_ runtime: WorkRuntime, for comic: ComicIdentity) {
            runtimes[comic] = runtime
        }

        mutating func removeRuntime(_ comic: ComicIdentity) {
            runtimes[comic] = nil
        }

        mutating func clearRuntimes() {
            runtimes.removeAll()
        }

        var runtimeComicIDs: Set<ComicIdentity> {
            Set(runtimes.keys)
        }

        private var coverRuns: [ComicIdentity: CoverRunState] = [:]

        func coverRun(_ comic: ComicIdentity) -> CoverRunState? {
            coverRuns[comic]
        }

        func hasCoverRun(_ comic: ComicIdentity) -> Bool {
            coverRuns[comic] != nil
        }

        func coverRunTasks() -> [Task<Void, Never>] {
            coverRuns.values.map(\.task)
        }

        var coverComicIDs: Set<ComicIdentity> {
            Set(coverRuns.keys)
        }

        mutating func setCoverRun(_ run: CoverRunState, for comic: ComicIdentity) {
            coverRuns[comic] = run
        }

        @discardableResult
        mutating func removeCoverRun(_ comic: ComicIdentity) -> CoverRunState? {
            coverRuns.removeValue(forKey: comic)
        }

        mutating func clearCoverRuns() {
            coverRuns.removeAll()
        }

        // MARK: Host 重启屏障与代次

        private var hostRestarting: Set<ComicIdentity> = []
        private var hostGenerations: [ComicSourceID: UInt64] = [:]

        func isHostRestarting(_ comic: ComicIdentity) -> Bool {
            hostRestarting.contains(comic)
        }

        mutating func insertHostRestart(_ comic: ComicIdentity) {
            hostRestarting.insert(comic)
        }

        mutating func removeHostRestart(_ comic: ComicIdentity) {
            hostRestarting.remove(comic)
        }

        func hostGeneration(for sourceID: ComicSourceID) -> UInt64 {
            hostGenerations[sourceID, default: 0]
        }

        mutating func bumpHostGeneration(for sourceID: ComicSourceID) {
            hostGenerations[sourceID, default: 0] &+= 1
        }
    }

    // MARK: - 内部状态

    /// 单个运行中作品的停止标记；置位后协作式循环尽快停止。
    ///
    /// 用户暂停与 Host 重启都只需要「尽快退出」这一语义，停止原因由各自入口记录，不在运行控制里区分。
    final class RunControl {
        private(set) var isStopped = false

        func stop() {
            isStopped = true
        }
    }

    struct RunState {
        let token: UUID
        let task: Task<Void, Never>
    }

    /// 一个独立封面任务的身份与句柄；token 用于拒绝被暂停或替换后的旧结果。
    struct CoverRunState {
        let token: UUID
        let task: Task<Void, Never>
    }

    struct ChapterRuntime {
        let identity: ChapterIdentity
        var state: DownloadState
        /// 单位总数（章节信息＋后续分页＋页图片）；打开章节前未知。
        var totalUnitCount: Int?
        /// 已完成单位数（含缓存复用与已下载页）。
        var completedUnitCount: Int
    }

    struct WorkRuntime {
        let comic: ComicIdentity
        let title: String
        let authors: [String]
        var cover: ComicImageSource
        var coverState: DownloadState
        var chapters: [ChapterRuntime]
        /// 作品级章节计数缓存：只以持久化投影为准，运行时不自行统计。
        var chapterCount: Int
        var completedChapterCount: Int
    }
}
