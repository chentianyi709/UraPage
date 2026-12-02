import Alamofire
import Foundation

extension ShenshiSourceClient {
    /// 请求绅士移动端漫画详情 HTML，并转换为来源专属展示模型。
    ///
    /// 章节目录首屏只渲染前若干条，剩余条目按网页同款接口并行补齐。
    func detail(comicID: String) async throws -> ShenshiComicDetail {
        let path = try Self.detailPath(for: comicID)
        return try await read { state in
            let parsed = try await state.session
                .request("/\(path)")
                .shenshiParsedTextResponse { html in
                    try ShenshiComicDetailHTMLParser.parse(from: html, comicID: comicID)
                }

            return try await Self.mergingChapterPages(parsed, comicID: comicID, state: state)
        }
    }

    /// 补齐章节列表的剩余分页：并行请求所有缺页，按页码顺序合并；返回 `code != 0` 视为协议错误，坏条目跳过。
    private static func mergingChapterPages(
        _ parsed: ShenshiParsedDetail,
        comicID: String,
        state: ShenshiPreparedState,
    ) async throws -> ShenshiComicDetail {
        guard let paging = parsed.chapterPaging else {
            return parsed.detail
        }

        // 首屏分页信息里的 loaded 是原始 DOM 条目数；解析可能跳过坏条目，这里按章节身份去重。
        var chapters: [ShenshiChapter] = []
        var chapterIDs = Set<ChapterIdentity>()
        for chapter in parsed.detail.chapters where chapterIDs.insert(chapter.identity).inserted {
            chapters.append(chapter)
        }

        do {
            let pages = paging.remainingPages
            if !pages.isEmpty {
                let responses = try await fetchChapterPages(pages, paging: paging, state: state)

                for page in pages {
                    guard let response = responses[page] else { continue }

                    for entry in response.list {
                        guard let chapter = makeShenshiChapter(from: entry, comicID: comicID),
                              chapterIDs.insert(chapter.identity).inserted
                        else { continue }

                        chapters.append(chapter)
                    }

                    if response.ended == 1 || chapters.count >= paging.total {
                        break
                    }
                }
            }
        } catch let error as CancellationError {
            throw error
        } catch {
            AppLogger.error(
                "章节分页加载失败，id=\(comicID)，errorType=\(String(reflecting: type(of: error)))",
                category: "Shenshi.Detail",
            )
            // 任一分页失败即视为整份章节目录失败，不保留首屏残缺列表。
            return parsed.detail.replacingChapters([], loadFailure: true)
        }

        // 网页按用户偏好可能倒序渲染；统一改回阅读顺序（第 1 話在前），
        // 与「开始阅读固定打开最旧一章」的约定一致。
        if paging.order == "desc" {
            chapters.reverse()
        }

        return parsed.detail.replacingChapters(chapters, loadFailure: false)
    }

    /// 并行请求章节分页，返回以页码为键的结果；任一页失败由调用方标记章节失败，详情主体不失败。
    private static func fetchChapterPages(
        _ pages: [Int],
        paging: ShenshiChapterPaging,
        state: ShenshiPreparedState,
    ) async throws -> [Int: ShenshiChapterListResponseDTO] {
        let session = state.session
        let albumID = paging.albumID
        let order = paging.order

        return try await withThrowingTaskGroup(
            of: (Int, ShenshiChapterListResponseDTO).self,
            returning: [Int: ShenshiChapterListResponseDTO].self,
        ) { group in
            for page in pages {
                group.addTask {
                    let response = try await session
                        .request(
                            "/",
                            method: .get,
                            parameters: [
                                "ctl": "photos",
                                "act": "chapters",
                                "sid": albumID,
                                "page": page,
                                "order": order,
                            ],
                            encoding: URLEncoding(destination: .queryString),
                        )
                        .shenshiParsedTextResponse { text in
                            try JSONDecoder().decode(
                                ShenshiChapterListResponseDTO.self,
                                from: Data(text.utf8),
                            )
                        }

                    guard response.code == 0 else {
                        throw ShenshiAPIError.invalidResponse
                    }

                    return (page, response)
                }
            }

            var responses: [Int: ShenshiChapterListResponseDTO] = [:]
            for try await (page, response) in group {
                responses[page] = response
            }
            return responses
        }
    }

    /// 使用操作发生时的当前 Base URL 生成一个可分享的完整详情地址。
    func detailPageURL(comicID: String) async throws -> URL {
        let path = try Self.detailPath(for: comicID)
        let state = try await preparedState()
        try Task.checkCancellation()
        return state.baseURL.appending(path: path)
    }

    /// 校验作品 ID，并返回详情请求与复制链接共同使用的相对路径。
    private static func detailPath(for comicID: String) throws -> String {
        guard !comicID.isEmpty, comicID.utf8.allSatisfy({ (48 ... 57).contains($0) }) else {
            throw ComicSourceError.invalidIdentity
        }

        return "photos-index-aid-\(comicID).html"
    }
}
