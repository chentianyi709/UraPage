import Alamofire

extension BikaSourceClient {
    /// 获取漫画详情和全部章节页，并映射为单个详情展示值。
    ///
    /// 章节接口与主详情并行请求；章节失败只标记章节状态，不让整个详情页失败。
    func detail(for identity: ComicIdentity) async throws -> BikaComicDetail {
        async let response = detailResponse(comicID: identity.comicID)
        async let chapterResult = chapterDTOsResult(for: identity.comicID)

        let resolvedResponse = try await response
        let resolvedChapterResult = await chapterResult
        try Task.checkCancellation()

        let (chapters, chapterLoadFailure): ([BikaEpisodeDTO], Bool) = switch resolvedChapterResult {
        case let .loaded(chapters):
            (chapters, false)

        case .failed:
            ([], true)

        case .cancelled:
            throw CancellationError()
        }

        return try makeBikaComicDetail(
            from: resolvedResponse.comic,
            chapterDTOs: chapters,
            requestedIdentity: identity,
            chapterLoadFailure: chapterLoadFailure,
        )
    }

    /// 章节分页的独立结果；失败不向上抛，由详情页展示章节弹窗失败状态。
    private func chapterDTOsResult(for comicID: String) async -> BikaChapterLoadResult {
        do {
            let chapters = try await episodeDTOs(for: comicID)
            return .loaded(chapters)
        } catch is CancellationError {
            return .cancelled
        } catch {
            AppLogger.error(
                "章节列表加载失败，id=\(comicID)，errorType=\(String(reflecting: type(of: error)))",
                category: "Bika.Detail",
            )
            return .failed
        }
    }

    /// 请求一份经过响应包装校验的漫画主详情。
    private func detailResponse(comicID: String) async throws -> BikaComicDetailResponseDTO {
        try await read { state in
            try await state.session
                .request("comics/\(comicID)", method: .get)
                .bikaDecodedResponse(as: BikaComicDetailResponseDTO.self)
        }
    }

    /// 并行请求全部章节分页；任一分页失败即整份章节列表失败。
    private func episodeDTOs(for comicID: String) async throws -> [BikaEpisodeDTO] {
        let firstPage = try await episodePage(comicID: comicID, page: 1)
        return try await allPagedDocuments(firstPage: firstPage) { page in
            try await self.episodePage(comicID: comicID, page: page)
        }
    }

    /// 请求并返回一个经过响应包装校验的章节页。
    private func episodePage(comicID: String, page: Int) async throws -> BikaEpisodesPageDTO {
        let response = try await read { state in
            try await state.session
                .request(
                    "comics/\(comicID)/eps",
                    method: .get,
                    parameters: ["page": page],
                    encoding: URLEncoding(destination: .queryString),
                )
                .bikaDecodedResponse(as: BikaEpisodesResponseDTO.self)
        }
        return response.eps
    }
}

/// 哔咔详情页中独立章节请求的结果；章节失败不作为详情失败。
private enum BikaChapterLoadResult: Sendable {
    case loaded([BikaEpisodeDTO])
    case failed
    case cancelled
}
