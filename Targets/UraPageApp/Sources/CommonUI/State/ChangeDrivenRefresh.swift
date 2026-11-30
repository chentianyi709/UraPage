import Foundation

/// 数据变更驱动的页面刷新：订阅一个或多个持久化实体，合并短时间内的多次写入，
/// 页面不可见时只记脏、切回时补读一次。
///
/// 「订阅放在模型里而不是视图 `.task`」是既有约定：切走书架 tab 时不能丢订阅。
/// 书签页与历史页的订阅/防抖/可见性逻辑逐行相同，收敛到这里，页面模型只提供 `refresh` 闭包。
@MainActor
final class ChangeDrivenRefresh {
    private let onChange: @MainActor () -> Void
    private let debouncer = Debouncer()
    private var tasks: [Task<Void, Never>] = []
    private var isActive = true
    private var hasPendingChange = false

    /// `onChange` 在防抖窗口结束且页面可见时调用；由模型转发到自己的 `refresh()`。
    init(onChange: @escaping @MainActor () -> Void) {
        self.onChange = onChange
    }

    /// 开始观察指定实体的写入；重复调用保持单条订阅。
    ///
    /// 普通写入由 SwiftData 在 `save()` 时自动发通知；批量写不发，由写方补一次
    /// （见 `PersistentChangeSignal.postBatchChange`）。
    func start(entities: [String]) {
        guard tasks.isEmpty else { return }

        tasks = entities.map { entity in
            Task { [weak self] in
                for await _ in PersistentChangeSignal.changes(entityName: entity) {
                    guard let self else { return }

                    handleChange()
                }
            }
        }
    }

    /// 由视图在 `.task(id:)` 里同步可见性：切走暂停刷新，切回补一次。
    func setActive(_ active: Bool) {
        isActive = active
        guard active, hasPendingChange else { return }

        hasPendingChange = false
        onChange()
    }

    deinit {
        // Task 是 Sendable，deinit 直接取消订阅；防抖任务由 Debouncer 自己的 deinit 取消。
        tasks.forEach { $0.cancel() }
    }

    /// 300 毫秒内的多次写入合并成一次刷新。
    private func handleChange() {
        guard isActive else {
            hasPendingChange = true
            debouncer.cancel()
            return
        }

        debouncer.schedule { [weak self] in
            guard let self else { return }

            // 排队期间切走了：不查库，切回时由 `setActive(true)` 补读。
            guard isActive else {
                hasPendingChange = true
                return
            }

            onChange()
        }
    }
}
