import SwiftUI

/// 公共漫画卡片需要的最小投影，以及来源自有的封面装饰。
///
/// 来源列表项保留自己的全部字段；公共列表只依赖本协议取标题／副标题／封面和叠层，
/// 不认识「更新」「完结」等任何来源语义。装饰只覆盖封面区域，由来源决定内容；
/// 角标/日期等通用视觉可复用 `ComicCoverBadge`、`ComicCoverDateText`。
protocol ComicCardPresentable: Identifiable, Sendable where ID == ComicIdentity {
    /// 画卡片需要的公共投影。
    var card: ComicListItem { get }

    /// 来源自有的封面装饰；没有装饰的类型实现为 `EmptyView`。
    associatedtype CoverDecoration: View

    /// 构造封面装饰；在 MainActor 上由卡片调用，来源可直接读取本源 item 字段。
    @MainActor
    @ViewBuilder
    func makeCoverDecoration() -> CoverDecoration
}

extension ComicCardPresentable {
    /// 卡片、导航与去重共用的完整身份；来源 item 不需要重复转发。
    var id: ComicIdentity {
        card.id
    }

    var identity: ComicIdentity {
        card.identity
    }
}

extension ComicListItem: ComicCardPresentable {
    var card: ComicListItem {
        self
    }

    func makeCoverDecoration() -> EmptyView {
        EmptyView()
    }
}
