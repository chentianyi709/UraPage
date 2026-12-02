/// 详情页章节列表中的一条：阅读页 `aid` 身份与展示标题。
///
/// 单章节作品详情页没有章节列表，由详情映射合成唯一章节（`chapterID` 等于作品 ID）；
/// 多章节作品在来源层完成后按阅读顺序排列（第 1 話在前）。
struct ShenshiChapter: Hashable, Sendable {
    /// 章节身份：`chapterID` 是阅读页 `photos-item-aid-<aid>` 的数字 ID。
    let identity: ChapterIdentity

    /// 章节展示标题；首屏取 HTML 文本，补页取接口 `name`，不自行拼接编号。
    let title: String
}

/// 章节列表的分页信息：首屏只渲染前若干条，其余通过 `ctl=photos&act=chapters` 补齐。
struct ShenshiChapterPaging: Equatable, Sendable {
    /// 作品（相册）ID，分页接口的 `sid`。
    let albumID: String

    /// 网页声明的章节总数。
    let total: Int

    /// 首屏每页渲染的条数。
    let limit: Int

    /// 首屏实际渲染的原始条目数（含解析会跳过的坏条目）。
    let loaded: Int

    /// 网页当前的排序方向（`asc`／`desc`）；补页必须与首屏一致，否则章节顺序会错。
    let order: String

    /// 是否还有未解析的章节。
    var hasMore: Bool {
        loaded < total
    }

    /// 需要补齐的分页页码（从 1 开始，跳过首屏那一页）。
    var remainingPages: [Int] {
        guard hasMore, limit > 0 else { return [] }

        let totalPages = (total + limit - 1) / limit
        let firstMissing = loaded / limit + 1
        guard firstMissing <= totalPages else { return [] }

        return Array(firstMissing ... totalPages)
    }
}

/// 详情页一次解析的结果：首屏展示模型与章节列表分页信息。
struct ShenshiParsedDetail: Sendable {
    let detail: ShenshiComicDetail
    let chapterPaging: ShenshiChapterPaging?
}
