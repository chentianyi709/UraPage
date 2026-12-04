import Foundation

/// 绅士来源模块的唯一公开入口，共享同一个稳定 Source Client。
///
/// 已暴露浏览、详情、图片、章节、Host 与账号（登录/退出/资料）能力。
/// 评论为只读能力，写操作尚未接入。
struct ShenshiServices: ComicSourceRuntime, SourceHostSettingsProviding, Sendable {
    let sourceID = ComicSourceID.shenshi

    /// 本源唯一账号 owner：登录/退出、展示资料与访问事实。
    let account: ShenshiAccount

    private let chapterContent: ShenshiChapterContentService
    private let client: ShenshiSourceClient

    /// 来源设置页的线路能力：读取候选与切换地址都走本源 Client 的串行 Host 操作。
    let hostSettings: SourceHostSettings

    /// 由本源 Module 创建稳定绅士 Client。
    ///
    /// `@MainActor`：账号 owner 是 MainActor 隔离的，组合根只在 MainActor 装配一次。
    @MainActor
    init() {
        let discovery = ShenshiHostDiscovery()
        let hostProvider = SourceHostProvider(sourceID: .shenshi) {
            try await discovery.discoverCandidates()
        }

        let access = ShenshiAccountAccessStore()
        let client = ShenshiSourceClient(
            hostProvider: hostProvider,
            access: access,
        )
        self.client = client
        hostSettings = SourceHostSettings(
            loadSnapshot: {
                try await SourceHostSelectionOperation.run { try await client.hostSelectionSnapshot() }
            },
            selectHost: { baseURL in
                try await SourceHostSelectionOperation.run { try await client.selectHost(baseURL: baseURL) }
            },
        )
        account = ShenshiAccount(client: client, access: access)
        chapterContent = ShenshiChapterContentService(client: client)
    }

    func chapterContentService() -> any SourceChapterContentService {
        chapterContent
    }

    /// 转发绅士 Client 的 Host 切换成功事件；下载据此重启本源当前线路上的在途章节。
    func hostChangeStream() async -> AsyncStream<SourceHostChange> {
        await client.hostChangeStream()
    }

    /// 网页登录上下文：同一线路的登录页、账号页与移动端 UA，供 WKWebView 打开登录页。
    func webLoginContext() async throws -> ShenshiWebLoginContext {
        try await SourceServiceOperation.run(failureMessage: "登录页打开失败", category: "Shenshi.Account") {
            try await client.webLoginContext()
        }
    }

    /// 网页登录完成后用证据收尾：提取 Cookie → 验证「我的空間」→ 落盘 → 发布已登录。
    ///
    /// - Returns: `.pending` 表示证据还不足以证明登录成功（没有适用 Cookie，或账号页仍是登录页），
    ///   由登录页继续等待；`.authenticated` 表示凭证与资料已经落盘并发布。
    /// - Throws: 真实的网络、解析或凭证保存失败；「尚未登录」不抛错，也不记失败日志。
    func login(
        context: ShenshiWebLoginContext,
        evidence: SourceWebLoginEvidence,
    ) async throws -> SourceWebLoginOutcome {
        let cookieHeader = ShenshiCredential.cookieHeader(
            from: evidence.cookies,
            for: context.accountURL,
        )
        guard !cookieHeader.isEmpty else {
            return .pending
        }

        return try await SourceServiceOperation.run(
            failureMessage: "网页登录验证失败",
            category: "Shenshi.Account",
        ) {
            guard let result = try await client.authenticatedResult(
                context: context,
                cookieHeader: cookieHeader,
            ) else {
                return SourceWebLoginOutcome.pending
            }

            try await account.adopt(result)
            return .authenticated
        }
    }

    /// 退出绅士账号：清除凭证与展示资料；返回是否成功（失败提示由页面给出）。
    @discardableResult
    func logout() async -> Bool {
        await account.logout()
    }

    /// 页面组合边界工厂：每次返回新的页面级图片会话。
    func makeBrowsingImages() -> any ComicImageService {
        SourceBrowsingImageService(source: ShenshiBrowsingImageSource(client: client))
    }

    /// 获取绅士移动端首页推荐分区。
    func homeSections() async throws -> [ShenshiHomeSection] {
        try await SourceServiceOperation.run(failureMessage: "推荐页加载失败", category: "Shenshi.Recommended") {
            try await client.homeSections()
        }
    }

    /// 获取指定分类和页码的更新漫画。
    func latest(page: Int, categoryID: Int?) async throws -> ShenshiLatestPage {
        try await SourceServiceOperation.run(
            failureMessage: "更新页加载失败，page=\(page)",
            category: "Shenshi.Latest",
        ) {
            try await client.latest(page: page, categoryID: categoryID)
        }
    }

    /// 获取指定周期与分类的收藏排行榜。
    func ranking(
        period: ShenshiRankingPeriod,
        categoryID: Int?,
        page: Int,
    ) async throws -> ShenshiRankingPage {
        try await SourceServiceOperation.run(
            failureMessage: "排行榜加载失败，page=\(page)",
            category: "Shenshi.Ranking",
        ) {
            try await client.ranking(period: period, categoryID: categoryID, page: page)
        }
    }

    /// 使用关键词和页码搜索漫画。
    func searchComics(query: String, page: Int) async throws -> [ShenshiListItem] {
        try await SourceServiceOperation.run(
            failureMessage: "搜索结果加载失败，page=\(page)",
            category: "Shenshi.Search",
        ) {
            try await client.searchComics(query: query, page: page)
        }
    }

    /// 获取指定发布者的一页投稿及下一页游标。
    func publisherComics(
        publisher: ShenshiComicPublisher,
        cursor: String?,
    ) async throws -> ShenshiPublisherComicPage {
        try await SourceServiceOperation.run(
            failureMessage: "投稿列表加载失败，uid=\(publisher.id)",
            category: "Shenshi.Publisher",
        ) {
            try await client.publisherComics(publisher: publisher, cursor: cursor)
        }
    }

    /// 使用详情页已解析的标签导航 key 与页码获取该标签的漫画列表。
    func tagComics(tag: ShenshiComicTag, page: Int) async throws -> ShenshiTagComicPage {
        try await SourceServiceOperation.run(
            failureMessage: "标签作品加载失败，page=\(page)",
            category: "Shenshi.Tag",
        ) {
            try await client.tagComics(tag: tag, page: page)
        }
    }

    /// 读取绅士作品评论页；回复随页面一起返回。
    func comments(comicID: String) async throws -> ComicCommentPage {
        try await SourceServiceOperation.run(
            failureMessage: "评论加载失败，id=\(comicID)",
            category: "Shenshi.Comments",
        ) {
            try await client.comments(comicID: comicID)
        }
    }

    /// 获取绅士漫画详情；身份是否属于本源由跨来源入口校验一次，这里不重复判断。
    func detail(for identity: ComicIdentity) async throws -> ShenshiComicDetail {
        try await SourceServiceOperation.run(
            failureMessage: "漫画详情加载失败，id=\(identity.comicID)",
            category: "Shenshi.Detail",
        ) {
            try await client.detail(comicID: identity.comicID)
        }
    }

    /// 生成当前 Base URL 下的可分享详情地址。
    func detailPageURL(comicID: String) async throws -> URL {
        try await SourceServiceOperation.run(
            failureMessage: "详情地址生成失败，id=\(comicID)",
            category: "Shenshi.Detail",
        ) {
            try await client.detailPageURL(comicID: comicID)
        }
    }
}
