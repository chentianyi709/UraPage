import SwiftUI

/// 绅士封面装饰：网页给出日期时，在封面右下角展示相对日期。
///
/// 日期文案与禁漫列表、阅读历史共用 `ComicCoverDateText` / `RelativeDateText`；
/// 本源只决定“什么时候显示”，位置与样式由公共组件统一，避免各来源各写一套。
struct ShenshiCoverDecoration: View {
    let item: ShenshiListItem

    var body: some View {
        if let updatedAt = item.updatedAt {
            ComicCoverDateText(date: updatedAt)
        }
    }
}

extension ShenshiListItem: ComicCardPresentable {
    typealias CoverDecoration = ShenshiCoverDecoration

    func makeCoverDecoration() -> ShenshiCoverDecoration {
        ShenshiCoverDecoration(item: self)
    }
}
