/// 保存绅士详情页当前只读展示需要的来源专属数据。
struct ShenshiComicDetail: ComicDetailContentProviding {
    let identity: ComicIdentity
    let title: String
    let publisher: ShenshiComicPublisher?
    let category: ShenshiLatestCategory?
    let pageCount: Int?
    let favoriteCount: Int?
    let commentCount: Int?
    let summary: String
    let comicTags: [ShenshiComicTag]
    let cover: ComicImageSource
    let relatedComics: [ComicListItem]

    /// 章节目录：单章节作品由映射层合成唯一章节，多章节作品来自网页章节列表。
    let chapters: [ShenshiChapter]

    /// 章节列表单独加载失败；详情主体照常展示，章节弹窗展示失败提示。
    let chapterLoadFailure: Bool

    /// 用补齐分页后的章节替换首屏解析结果；`loadFailure` 标记章节目录整体不可用。
    ///
    /// 两者一起传，避免出现「标记失败但仍有章节」的半状态。
    func replacingChapters(_ chapters: [ShenshiChapter], loadFailure: Bool) -> Self {
        Self(
            identity: identity,
            title: title,
            publisher: publisher,
            category: category,
            pageCount: pageCount,
            favoriteCount: favoriteCount,
            commentCount: commentCount,
            summary: summary,
            comicTags: comicTags,
            cover: cover,
            relatedComics: relatedComics,
            chapters: chapters,
            chapterLoadFailure: loadFailure,
        )
    }

    /// 把网页唯一提供的发布者名称交给统一作者展示行。
    var authorNames: [String] {
        publisher.map { [$0.name] } ?? []
    }

    /// 网页只提供一个分类与一组标签；分类放在前面，空组由展示层跳过。
    var tagGroups: [ComicTagGroup] {
        [
            ComicTagGroup(kind: .category, values: category.map { [$0.title] } ?? []),
            ComicTagGroup(kind: .tag, values: comicTags.map(\.name)),
        ]
    }

    /// 绅士网页只提供图片数量与收藏数，顺序与页面上的排列一致。
    var fields: [ComicDetailField] {
        [
            pageCount.map(ComicDetailField.pageCount),
            favoriteCount.map(ComicDetailField.favoriteCount),
        ].compactMap(\.self)
    }
}
