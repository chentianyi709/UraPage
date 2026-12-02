import Foundation
import ReerCodable

/// 解码 `ctl=photos&act=chapters` 返回的章节分页。
///
/// 详情页首屏只渲染前 `limit` 条章节，其余由网页按同一接口分页返回；
/// `code` 非 0 视为协议错误，`ended` 为 1 表示没有下一页。
@Decodable
struct ShenshiChapterListResponseDTO: Decodable, ReerCodableDelegate, Sendable {
    let code: Int
    let list: [ShenshiChapterEntryDTO]
    let total: Int
    let page: Int
    let ended: Int
}

/// 分页里的一条章节；`id` 是阅读页 `aid`。
@Decodable
struct ShenshiChapterEntryDTO: Decodable, ReerCodableDelegate, Sendable {
    let id: Int

    /// 接口返回的章节序号；当前展示使用服务端 `name`，不使用序号拼造标题。
    let idx: Int

    let name: String
}

/// 把分页条目转换为章节展示值；`id` 非正数视为坏条目，由调用方跳过。
func makeShenshiChapter(from entry: ShenshiChapterEntryDTO, comicID: String) -> ShenshiChapter? {
    guard entry.id > 0 else { return nil }

    return ShenshiChapter(
        identity: ChapterIdentity(
            comic: ComicIdentity(sourceID: .shenshi, comicID: comicID),
            chapterID: String(entry.id),
        ),
        title: entry.name,
    )
}
