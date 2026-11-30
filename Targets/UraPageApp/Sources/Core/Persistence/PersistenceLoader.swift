import Foundation

/// 进程级 Store 的懒装配：首次使用时创建 ModelActor，创建失败不缓存、下一次调用重试。
///
/// 各 Store 的「Task 懒加载 + 失败清 task」逻辑逐行相同；集中到这里后，
/// Store 只需持有 loader 并转发 `value()`，装配失败的重试语义只有一份实现。
actor PersistenceLoader<Persistence: Actor> {
    private let make: @Sendable () async throws -> Persistence
    private var task: Task<Persistence, any Error>?

    init(_ make: @escaping @Sendable () async throws -> Persistence) {
        self.make = make
    }

    /// 返回已装配的持久化 actor；并发调用共享同一次装配。
    func value() async throws -> Persistence {
        if let task {
            return try await task.value
        }

        let task = Task { try await make() }
        self.task = task
        do {
            // 成功即缓存：同一个进程级 ModelActor/ModelContainer 只创建一次；
            // 清掉缓存会在每次读取时重建容器（书签每颗胶囊、每次刷新都会命中）。
            return try await task.value
        } catch {
            // 装配失败不留失败缓存：下次调用重新尝试。
            self.task = nil
            throw error
        }
    }
}
