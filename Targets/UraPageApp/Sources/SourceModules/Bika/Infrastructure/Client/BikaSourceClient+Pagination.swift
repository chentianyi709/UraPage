import Alamofire

/// 哔咔分页响应的公共形状：页码、总页数与本页条目。
///
/// 章节列表与章节内容两个接口的响应结构一致，用本协议让分页边界校验只实现一次。
protocol BikaPagedResponse {
    associatedtype Element

    var page: Int { get }
    var pages: Int { get }
    var docs: [Element] { get }
}

extension BikaSourceClient {
    /// 并行请求全部分页并按页码顺序合并 `docs`。
    ///
    /// 首页必须从第 1 页开始；后续每一页都必须与首页的 `page`/`pages` 对齐，
    /// 否则视为分页错位并暴露响应级错误（不猜测、不补齐）。
    /// 任一分页请求失败或校验失败，整份结果失败；调用方按整份章节列表加载失败处理。
    func allPagedDocuments<Page: BikaPagedResponse & Sendable>(
        firstPage: Page,
        fetch: @escaping @Sendable (_ page: Int) async throws -> Page,
    ) async throws -> [Page.Element] {
        guard firstPage.page == 1, firstPage.pages > 0 || firstPage.docs.isEmpty else {
            throw BikaAPIError.invalidResponse
        }

        var documents = firstPage.docs
        guard firstPage.pages > 1 else {
            return documents
        }

        let pages = Array(2 ... firstPage.pages)
        try Task.checkCancellation()
        let responses = try await withThrowingTaskGroup(
            of: (Int, Page).self,
            returning: [Int: Page].self,
        ) { group in
            for page in pages {
                group.addTask {
                    try await (page, fetch(page))
                }
            }

            var responses: [Int: Page] = [:]
            for try await (page, response) in group {
                responses[page] = response
            }
            return responses
        }

        for page in pages {
            guard let response = responses[page] else {
                throw BikaAPIError.invalidResponse
            }
            guard response.page == page, response.pages == firstPage.pages else {
                throw BikaAPIError.invalidResponse
            }

            documents.append(contentsOf: response.docs)
        }

        return documents
    }
}
