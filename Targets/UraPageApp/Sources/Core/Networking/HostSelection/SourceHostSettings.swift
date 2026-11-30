import Foundation

/// 来源设置页需要的服务器线路能力（读候选／切换地址）。
///
/// 由各来源 Services 暴露同一份值，公共设置页不再为每个来源写两个转发方法；
/// 闭包由来源在构造 Services 时绑定自己的 Client，类型擦除后仍保留
/// `SourceHostOperationRunner` 的串行与失败语义。
struct SourceHostSettings: Sendable {
    /// 读取当前候选与已选地址。
    let loadSnapshot: @Sendable () async throws -> SourceHostSelectionSnapshot

    /// 提交一次线路切换；成功后才返回新快照，失败保留原环境。
    let selectHost: @Sendable (URL) async throws -> SourceHostSelectionSnapshot

    func snapshot() async throws -> SourceHostSelectionSnapshot {
        try await loadSnapshot()
    }

    func select(baseURL: URL) async throws -> SourceHostSelectionSnapshot {
        try await selectHost(baseURL)
    }
}
