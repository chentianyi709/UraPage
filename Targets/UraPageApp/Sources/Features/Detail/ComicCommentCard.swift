import SwiftUI

/// 一条顶级评论：头像／名称／时间／正文，以及可展开的回复。
struct ComicCommentCard: View {
    let comment: ComicComment
    let controller: ComicCommentsController

    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                ComicCommentAvatar(reference: comment.avatar, size: 38)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 6) {
                    Text(comment.nickname.isEmpty ? "匿名用户" : comment.nickname)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)

                    Text(comment.displayContent)
                        .font(.subheadline)
                        .foregroundStyle(Color.textPrimary)
                        .lineSpacing(3)
                        .textSelection(.enabled)

                    metaRow
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if isExpanded {
                repliesSection
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.surface)
                // 卡片紧挨着排（行距 12），阴影半径一大就会糊到相邻卡片上；收成贴着底边的一层。
                .shadow(color: .black.opacity(0.05), radius: 3, x: 0, y: 1)
        }
    }

    /// 正文下方的一行：时间在左，展开回复在右。
    ///
    /// 整行至少 20pt（caption 行高约 15，上下各留一点）、内容垂直居中：右侧在
    /// 「查看更多回复」和「正在加载中 + 图标」之间切换，行高只要跟着内容走，整张卡片就会往下跳一下。
    /// 用 `minHeight` 而不是固定高度：系统字号调大时文字可以自己长高，不会被压住。
    /// 时间和入口都为空时整行不占位（否则会多出一条空白）。
    @ContentBuilder
    private var metaRow: some View {
        if !comment.dateText.isEmpty || showsRepliesAction {
            HStack(alignment: .center, spacing: 8) {
                if !comment.dateText.isEmpty {
                    Text(comment.dateText)
                        .font(.caption2)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Spacer(minLength: 8)

                if showsRepliesAction {
                    repliesToggle
                }
            }
            .frame(minHeight: 20)
        }
    }

    /// 评论本身带回复，或来源支持按需请求回复时，才显示展开入口。
    private var showsRepliesAction: Bool {
        !comment.replies.isEmpty
            || (controller.supportsRemoteReplies && comment.replyCount > 0)
    }

    private var repliesToggle: some View {
        Button(action: toggleReplies) {
            HStack(spacing: 4) {
                Text(isLoadingReplies ? "正在加载中" : (isExpanded ? "收起回复" : "查看更多回复"))
                    // 文案直接替换：默认会交叉淡入淡出，点起来像文字闪了一下。
                    .contentTransition(.identity)

                if isLoadingReplies {
                    // 图标压到 12pt：小于 caption 行高，出现时不把这行撑高。
                    ProgressView()
                        .scaleEffect(0.5)
                        .frame(width: 12, height: 12)
                        .tint(Color.brandPrimary)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Color.brandPrimary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// 远程回复正在请求。
    private var isLoadingReplies: Bool {
        remoteState?.isLoading ?? false
    }

    /// 回复要单独请求，且第一页还没取到。
    private var needsRemoteFirstPage: Bool {
        comment.replies.isEmpty
            && controller.supportsRemoteReplies
            && (remoteState?.page ?? 0) == 0
    }

    /// 已随评论返回的回复立即展开；需要单独请求的先显示加载态，取回后再展开。
    ///
    /// 展开与收起都在无动画事务里完成，文案和回复区一次性替换。
    private func toggleReplies() {
        // 请求在途时不响应第二次点击；控制器里也有同样的守卫，这里只是不再灰掉颜色。
        guard !isLoadingReplies else {
            return
        }

        if isExpanded {
            applyExpanded(false)
            return
        }

        guard needsRemoteFirstPage else {
            applyExpanded(true)
            return
        }

        // 失败也展开：让错误文案和「重试」落在回复区里，而不是静默退回原按钮。
        Task {
            await controller.loadReplies(commentID: comment.id)
            applyExpanded(true)
        }
    }

    private func applyExpanded(_ expanded: Bool) {
        var transaction = Transaction()
        transaction.animation = nil
        withTransaction(transaction) {
            isExpanded = expanded
        }
    }

    private var remoteState: ComicCommentsController.ReplyState? {
        controller.replies[comment.id]
    }

    private var displayedReplies: [ComicComment] {
        comment.replies.isEmpty ? remoteState?.comments ?? [] : comment.replies
    }

    @ContentBuilder
    private var repliesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(displayedReplies) { reply in
                ComicCommentReplyRow(reply: reply)
            }

            if let remoteState, remoteState.hasVisibleStatus {
                remoteRepliesStatus(remoteState)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 48)
    }

    /// 单独请求回复时的加载、失败与「加载更多」。三种状态同高，切换时不顶动展开区。
    @ContentBuilder
    private func remoteRepliesStatus(_ state: ComicCommentsController.ReplyState) -> some View {
        if state.isLoading {
            ProgressView()
                .controlSize(.small)
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        } else if let message = state.errorMessage {
            HStack(spacing: 8) {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(Color.textSecondary)

                Button("重试") {
                    Task { await controller.retryReplies(commentID: comment.id) }
                }
                .font(.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        } else if state.canLoadMore {
            Button("加载更多回复") {
                Task { await controller.loadMoreReplies(commentID: comment.id) }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.brandPrimary)
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        }
    }
}

extension ComicComment {
    /// 正文展示文案；空正文用一个空格占位。
    ///
    /// `Text("")` 会被压成零高度，空评论的卡片就比别的矮一行。
    /// 评论固定占一行比省掉这一行更好读：卡片高度一致，扫读时视线不会被带偏。
    /// 三个来源在映射时都已 trim，所以 `isEmpty` 足以判断正文是否为空。
    var displayContent: String {
        content.isEmpty ? " " : content
    }
}
