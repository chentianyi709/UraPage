import Foundation

extension ComicCommentsController {
    /// 展开时加载第 1 页回复；已经加载过的评论再次调用时追加下一页。
    func loadReplies(commentID: String) async {
        guard let loadReplies = provider.loadReplies else {
            return
        }

        let current = replies[commentID] ?? ReplyState()
        guard !current.isLoading else {
            return
        }

        // 已经取完的回复不再发请求；展开后续页由 `loadMoreReplies` 触发。
        guard current.page == 0 || current.canLoadMore else {
            return
        }

        let next = current.page + 1
        await requestReplies(commentID: commentID, page: next, replacing: current.page == 0) {
            try await loadReplies(commentID, next)
        }
    }

    /// 追加某条评论的下一页回复。
    func loadMoreReplies(commentID: String) async {
        guard let loadReplies = provider.loadReplies else {
            return
        }

        let current = replies[commentID] ?? ReplyState()
        guard !current.isLoading, current.canLoadMore else {
            return
        }

        let next = current.page + 1
        await requestReplies(commentID: commentID, page: next, replacing: false) {
            try await loadReplies(commentID, next)
        }
    }

    /// 失败后重试当前等待的回复页。
    func retryReplies(commentID: String) async {
        let current = replies[commentID] ?? ReplyState()
        if current.page == 0 {
            await loadReplies(commentID: commentID)
        } else {
            await loadMoreReplies(commentID: commentID)
        }
    }

    /// 统一的回复请求收尾：在途标记、去重追加与失败文案只写这一处。
    private func requestReplies(
        commentID: String,
        page: Int,
        replacing: Bool,
        request: @Sendable () async throws -> ComicCommentPage,
    ) async {
        let generation = repliesGeneration

        var state = replies[commentID] ?? ReplyState()
        state.isLoading = true
        state.errorMessage = nil
        replies[commentID] = state

        do {
            let result = try await request()
            try Task.checkCancellation()
            // 列表已经换过一轮，这次结果属于旧列表，丢弃。
            guard generation == repliesGeneration else {
                return
            }

            var updated = replies[commentID] ?? ReplyState()
            // 回复接口同样会因新回复插入导致页码后移，跨页去重不能只做在顶级评论上。
            let existingIDs = Set(updated.comments.map(\.id))
            let freshReplies = result.comments.filter { !existingIDs.contains($0.id) }
            updated.page = page
            updated.comments = replacing ? freshReplies : updated.comments + freshReplies
            updated.hasMore = resolvesHasMore(
                result,
                accumulatedCount: updated.comments.count,
                freshCount: freshReplies.count,
            )
            updated.isLoading = false
            updated.errorMessage = nil
            replies[commentID] = updated
        } catch {
            guard generation == repliesGeneration else {
                return
            }

            var updated = replies[commentID] ?? ReplyState()
            updated.isLoading = false
            // 显式取消不写错误文案，用户回来还能再点；来源内部取消按失败展示。
            if !(error is CancellationError && Task.isCancelled) {
                updated.errorMessage = displayMessage(for: error)
            }
            replies[commentID] = updated
        }
    }

    /// 折算「这一页之后还有没有下一页」。
    ///
    /// 来源给了 `hasMore` 就照它的；为 `nil`（拿不到页码与总页数，例如禁漫 `/forum`）时
    /// 用**累计**条数与总数比较——注意不能用本页条数，那等于「每页都小于总数」，
    /// 末页也会判真、白请求一页。
    ///
    /// `freshCount == 0` 一律判停：整页都是已有条目说明服务端没真正翻页，
    /// 继续请求只会原地打转。
    func resolvesHasMore(
        _ page: ComicCommentPage,
        accumulatedCount: Int,
        freshCount: Int,
    ) -> Bool {
        guard freshCount > 0 else {
            return false
        }

        if let hasMore = page.hasMore {
            return hasMore
        }

        // 连总数也没有：保守继续，撞到空页或整页重复时自然停下。
        guard page.total > 0 else {
            return true
        }

        return accumulatedCount < page.total
    }

    /// 来源错误转展示错误；无法归类时给通用网络提示。
    func displayError(for error: any Error) -> SourceLoadDisplayError {
        guard let error = error as? ComicSourceError else {
            return .unavailable
        }

        return SourceLoadDisplayError(error)
    }

    /// 只要文案时的便捷版本。
    func displayMessage(for error: any Error) -> String {
        displayError(for: error).message
    }
}
