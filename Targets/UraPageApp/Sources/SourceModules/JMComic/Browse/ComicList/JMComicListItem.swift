import Foundation

/// 禁漫列表展示项：公共卡片投影 + 本源装饰需要的字段。
///
/// 公共列表只依赖 `ComicCardPresentable`；本源字段（更新时间等）只在
/// `JMComicCoverDecoration` 中使用，公共层不认识它们的语义。
struct JMComicListItem: Identifiable, Sendable {
    /// 画卡片需要的公共投影。
    let card: ComicListItem

    /// 最近更新时间；服务端缺省为 0 时已在映射层归一化为 `nil`。
    let updatedAt: Date?
}
