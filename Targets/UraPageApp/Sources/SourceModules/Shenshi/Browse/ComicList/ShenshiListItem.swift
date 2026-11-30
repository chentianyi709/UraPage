import Foundation

/// 绅士列表展示项：公共卡片投影 + 本源封面日期。
///
/// 公共列表只依赖 `ComicCardPresentable`；网页附加信息里的日期只在本源解析并用于
/// 封面右下角展示，公共层不认识它的语义。
struct ShenshiListItem: Identifiable, Hashable, Sendable {
    /// 画卡片需要的公共投影。
    let card: ComicListItem

    /// 网页卡片附加信息中解析出的日期；没有日期或格式无法识别时为 `nil`。
    let updatedAt: Date?
}
