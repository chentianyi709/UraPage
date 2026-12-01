import Foundation

/// 哔咔列表展示项：公共卡片投影 + 本源完结状态。
///
/// 公共列表只依赖 `ComicCardPresentable`；`finished` 只在本源封面装饰中使用，
/// 公共层不认识“已完结”的语义。
struct BikaListItem: Identifiable, Sendable {
    /// 画卡片需要的公共投影。
    let card: ComicListItem

    /// 服务端 `/comics` 的 `finished` 字段；缺失时按未完结处理。
    let isFinished: Bool
}
