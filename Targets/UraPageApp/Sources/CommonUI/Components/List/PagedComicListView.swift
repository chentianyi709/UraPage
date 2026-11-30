import SwiftUI

/// 分页列表的空态与失败文案。
///
/// 空态与失败相关的四个字段总是同时出现，收成一个值一起传，避免每处调用都排一遍参数。
struct ListText {
    /// 空态标题与说明。
    let emptyTitle: String
    let emptyMessage: String

    /// 空态插图；搜索页传 `.search`，其余列表用默认空数据插图。
    var emptyIllustration: EmptyStateView.Illustration = .empty

    /// 首屏失败标题。
    let failureTitle: String
}

/// 公共漫画分页列表页：统一首屏骨架、空态、失败、追加与滚动行为。
///
/// 只编排“分页列表页”的展示状态；Query/Cursor、请求、文案与点击动作由来源页面提供。
/// `model` 由页面（生命周期 owner）在首次展示时创建并持有：页面重新出现时复用同一实例，
/// 保留已加载数据与滚动位置；请求在模型自身的任务里执行，因此页面离开不会取消在途请求。
/// 页面出现与查询变化都在这里按新查询驱动首屏加载（已加载完成时不重复请求）。
/// 条目遵循 `ComicCardPresentable`，来源装饰随条目自动渲染；页面级叠层由页面注入并透传。
struct PagedComicListView<
    Item: ComicCardPresentable,
    Query: Equatable & Sendable,
    Cursor: Sendable,
    CoverOverlay: View,
>: View {
    /// 空态与失败文案。
    let text: ListText

    /// 分页模型；由页面创建并持有，查询变化时页面也会直接用它继续加载。
    let model: PagingModel<Item, Query, Cursor>

    /// 当前查询；筛选变化与“前提菜单”的数据都会更新它。
    let query: Query

    /// 点击卡片；由页面决定 push 目标。
    let onSelect: (Item) -> Void

    /// 每张卡片封面上的叠层。
    let coverOverlay: (Item) -> CoverOverlay

    /// 不带封面叠层的列表（页面没有额外标记时）。
    init(
        text: ListText,
        model: PagingModel<Item, Query, Cursor>,
        query: Query,
        onSelect: @escaping (Item) -> Void,
    ) where CoverOverlay == EmptyView {
        self.init(
            text: text,
            model: model,
            query: query,
            onSelect: onSelect,
            coverOverlay: { _ in EmptyView() },
        )
    }

    /// 页面自带封面叠层：叠层内容由页面决定，公共列表不认识它。
    init(
        text: ListText,
        model: PagingModel<Item, Query, Cursor>,
        query: Query,
        onSelect: @escaping (Item) -> Void,
        @ContentBuilder coverOverlay: @escaping (Item) -> CoverOverlay,
    ) {
        self.text = text
        self.model = model
        self.query = query
        self.onSelect = onSelect
        self.coverOverlay = coverOverlay
    }

    var body: some View {
        ZStack {
            Color.pageBackground.ignoresSafeArea()

            content
        }
        .onAppear { model.loadIfNeeded(query: query) }
        .onChange(of: query) { _, newQuery in
            model.loadIfNeeded(query: newQuery)
        }
    }

    // MARK: - 状态

    private var content: some View {
        InitialLoadView(
            model: model,
            initialState: { $0.loadState },
            isEmpty: { $0.items.isEmpty },
        ) {
            ComicGridSkeletonView()
        } empty: {
            EmptyStateView(
                title: text.emptyTitle,
                message: text.emptyMessage,
                illustration: text.emptyIllustration,
            )
        } failure: { paging, error in
            LoadErrorView(title: text.failureTitle, message: error.message) {
                paging.retryInitialLoading()
            }
        } content: { paging in
            ComicGridContent(
                items: paging.items,
                onSelect: onSelect,
                isLoadingMore: paging.isLoadingMore,
                canLoadMore: paging.canLoadMore,
                loadMoreErrorMessage: paging.loadMoreError?.message,
                onLoadMore: { paging.loadMoreIfNeeded() },
                onRetryLoadMore: { paging.retryLoadMore() },
            ) { item, itemWidth, onSelect in
                ComicCardView(item: item, itemWidth: itemWidth, onSelect: onSelect) {
                    coverOverlay(item)
                }
            }
        }
    }
}
