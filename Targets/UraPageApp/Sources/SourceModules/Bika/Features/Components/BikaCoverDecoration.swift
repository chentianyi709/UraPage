import SwiftUI

/// 哔咔封面装饰：服务端标记完结时，在封面左上角显示「已完成」。
///
/// 标签视觉与位置复用公共 `ComicCoverBadge`，与禁漫「更新」保持一致；
/// 本源只决定是否显示，公共层不认识“已完成”的语义。
struct BikaCoverDecoration: View {
    let item: BikaListItem

    var body: some View {
        if item.isFinished {
            ComicCoverBadge(text: "已完成")
        }
    }
}

extension BikaListItem: ComicCardPresentable {
    typealias CoverDecoration = BikaCoverDecoration

    func makeCoverDecoration() -> BikaCoverDecoration {
        BikaCoverDecoration(item: self)
    }
}
