import SwiftUI

/// 评论弹窗：只展示头像、名称、时间与正文，回复在行内展开。
///
/// 页面级 `sheet` 的内容；首屏、分页与按需回复都由 `ComicCommentsController` 持有，
/// 这里只负责呈现与转发点击。
struct ComicCommentsSheet: View {
    @Environment(\.dismiss) private var dismiss

    let controller: ComicCommentsController

    @State private var scrollPosition = ScrollPosition()

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.pageBackground)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            Task {
                                await controller.reload()
                                // 骨架换回列表时 `ScrollView` 是新建的，但 `ScrollPosition` 会记住旧值，
                                // 显式归位才算真的回到顶部。
                                scrollPosition.scrollTo(y: 0)
                            }
                        } label: {
                            // 刷新中换成正圆 loading，箭头不再「不动地摆在那里」。
                            if controller.isReloading {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(Color.brandPrimary)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                        }
                        .accessibilityLabel(controller.isReloading ? "正在刷新评论" : "刷新评论")
                        .tint(.primary)
                        .disabled(controller.isReloading || controller.isLoadingMore)
                    }

                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .accessibilityLabel("关闭评论")
                        .tint(.primary)
                    }
                }
        }
        .task {
            // 只负责触发；请求由 controller 持有，不随这个视图的消失而取消。
            controller.loadIfNeeded()
        }
        // 与章节列表等弹窗同一套顶部过渡：内容滚到导航栏下方时渐隐模糊，而不是硬边。
        .appNavigationBarScrollEdgeEffect()
    }

    /// 已知总数时带上数量，否则只显示标题。
    private var title: String {
        controller.total > 0 ? "评论（\(controller.total)）" : "评论"
    }

    @ContentBuilder
    private var content: some View {
        switch controller.loadState {
        case .idle, .loading:
            ComicCommentsSkeleton()

        case let .failed(error):
            LoadErrorView(title: "评论加载失败", message: error.message) {
                Task { await controller.reload() }
            }
            .padding(.horizontal, 16)

        case .loaded:
            if controller.comments.isEmpty {
                emptyState
            } else {
                list
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("还没有评论", systemImage: "bubble.left")
        } description: {
            Text("这部作品暂时没有人留言")
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                ForEach(controller.comments) { comment in
                    ComicCommentCard(comment: comment, controller: controller)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)

            // 与漫画列表共用同一个分页页脚：加载中／失败重试／没有更多了。
            if controller.showsPaginationFooter {
                PaginationFooter(
                    isLoadingMore: controller.isLoadingMore,
                    canLoadMore: controller.canLoadMoreComments,
                    loadMoreErrorMessage: controller.loadMoreErrorMessage,
                    onRetryLoadMore: {
                        Task { await controller.loadMoreIfNeeded() }
                    },
                )
                .padding(.horizontal, 16)
            }

            Color.clear
                .frame(height: 16)
        }
        .scrollPosition($scrollPosition)
        // 滚到底部附近自动续载；是否真的发请求由控制器的 canLoadMore／isLoadingMore 守卫。
        .onApproachingBottom(prefetchScreens: 1.6) {
            Task { await controller.loadMoreIfNeeded() }
        }
    }
}
