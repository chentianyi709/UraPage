import Observation
import UIKit

/// 按「设置开关 + 当前是否有下载任务」控制屏幕常亮。
///
/// `UIApplication.isIdleTimerDisabled` 是进程级全局开关，只在真实结果变化时写入：
/// 开关关闭、下载任务全部结束、或设置被改回关闭都要复位，不能让它一直挂着耗电。
/// 订阅下载变更流负责「任务开始／结束」，并观察设置开关的变化。
///
/// 进程内**唯一**写 `isIdleTimerDisabled` 的地方：其它场景（例如 Reader）若要常亮，
/// 必须经由本控制器仲裁，不能各写各的，否则退出时会互相覆盖。
@MainActor
final class DownloadScreenAwakeController {
    @ObservationIgnored private let manager: DownloadManager
    @ObservationIgnored private let settings: DownloadSettingsStore
    @ObservationIgnored private var task: Task<Void, Never>?

    /// 当前是否已经接管了屏幕常亮；用来避免重复写同一个值。
    @ObservationIgnored private var isKeepingAwake = false

    init(manager: DownloadManager, settings: DownloadSettingsStore) {
        self.manager = manager
        self.settings = settings
    }

    /// 开始订阅下载变更并按当前状态求值一次；重复调用保持单条订阅。
    func start() {
        guard task == nil else { return }

        let manager = manager
        task = Task { [weak self] in
            let stream = await manager.makeChangeStream()
            var lastRevision: UInt64?
            for await change in stream {
                guard lastRevision != change.revision else { continue }

                lastRevision = change.revision
                await self?.refresh()
            }
        }

        observeSetting()
        Task { await refresh() }
    }

    /// 观察开关：`withObservationTracking` 的回调只触发一次，每次变化后重新注册。
    private func observeSetting() {
        withObservationTracking {
            _ = settings.keepsScreenAwakeWhileDownloading
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }

                observeSetting()
                await refresh()
            }
        }
    }

    /// 只在最终结果变化时写系统开关。
    private func refresh() async {
        let hasActiveDownloads = await manager.hasPendingOrActiveDownloads()
        setKeepingAwake(settings.keepsScreenAwakeWhileDownloading && hasActiveDownloads)
    }

    private func setKeepingAwake(_ keepAwake: Bool) {
        guard keepAwake != isKeepingAwake else { return }

        isKeepingAwake = keepAwake
        UIApplication.shared.isIdleTimerDisabled = keepAwake
        AppLogger.debug("屏幕常亮已\(keepAwake ? "开启" : "关闭")", category: "App.Download")
    }
}
