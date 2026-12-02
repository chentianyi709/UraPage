import Alamofire

extension ShenshiSourceClient {
    /// 请求指定章节的绅士 Reader 数据脚本，并解析该章的有序页面清单。
    func chapterContent(for identity: ChapterIdentity) async throws -> ShenshiResolvedChapterContent {
        // 来源和两段数字 ID 的格式已由公开 Service 入口完成边界校验。
        // 多章节作品的阅读页按章节 `aid` 区分；单章节作品的章节 ID 等于作品 ID。
        let chapterID = identity.chapterID
        let path = "photos-item-aid-\(chapterID).html"

        return try await read { state in
            try await state.session
                .request("/\(path)")
                .shenshiParsedTextResponse { script in
                    let pageURLStrings = try ShenshiReaderScriptParser.pageURLStrings(from: script)
                    return try makeShenshiResolvedChapterContent(
                        from: pageURLStrings,
                        identity: identity,
                        baseURL: state.baseURL,
                        userAgent: state.userAgent,
                    )
                }
        }
    }
}
