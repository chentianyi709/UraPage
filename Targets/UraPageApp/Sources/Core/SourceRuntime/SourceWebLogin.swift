import Foundation

/// 公共网页登录的页面配置：来源声明打开哪个页面、注入什么 UA、允许停留在哪些域。
///
/// 只描述 WebView 的加载规则，不携带来源业务；验证地址与凭证形态由来源在
/// `SourceWebLoginPage` 的 `verify` 闭包中决定。
struct SourceWebLoginConfiguration: Sendable, Equatable {
    /// WebView 打开的登录页。
    let loginURL: URL

    /// 与后续业务请求一致的 User-Agent。
    let userAgent: String

    /// 允许主框架与同域子框架停留的 HTTPS 域名（小写、不含端口）。
    let allowedHosts: [String]

    init(loginURL: URL, userAgent: String, allowedHosts: [String] = []) {
        self.loginURL = loginURL
        self.userAgent = userAgent

        var seen: Set<String> = []
        let candidates = [loginURL.host].compactMap(\.self) + allowedHosts
        self.allowedHosts = candidates
            .map { $0.lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

/// 网页登录期间可交给来源判断登录状态的原始材料。
///
/// 不限定凭证形态：Cookie 只按允许域名过滤，主框架与同域子框架的 HTTP 响应头
/// 原样保留（键统一小写）；来源自行决定取 Cookie、响应头字段还是两者组合。
/// 页面内 XHR／fetch 的响应头不在 WebKit 导航回调的可见范围内，不在此列。
struct SourceWebLoginEvidence: Sendable, Equatable {
    /// 当前主框架地址；尚未提交时为 `nil`。
    let pageURL: URL?

    /// 已观察到的主框架与同域子框架 HTTP 响应，按到达顺序保留最近若干条。
    let responses: [SourceWebLoginHTTPResponse]

    /// 允许域名下所有未过期的站点 Cookie，按名称、域、路径排序。
    let cookies: [SourceWebLoginCookie]
}

/// 网页登录观察到的一次 HTTP 导航响应。
struct SourceWebLoginHTTPResponse: Sendable, Equatable {
    let url: URL?
    let statusCode: Int
    let isForMainFrame: Bool

    /// 响应头；键统一转成小写，`Set-Cookie` 已排除（Cookie 由 `cookies` 单独提供）。
    let headerFields: [String: String]

    /// 按大小写不敏感的名称读取响应头。
    func header(_ name: String) -> String? {
        headerFields[name.lowercased()]
    }
}

/// 从 WebView Cookie 存储提取的值类型快照，不把 WebKit 对象交给来源。
struct SourceWebLoginCookie: Sendable, Equatable {
    let name: String
    let value: String
    let domain: String
    let path: String
    let expiresDate: Date?
    let isSecure: Bool
}

/// `verify` 的判定：继续等待，或来源已完成登录。
///
/// `.authenticated` 表示来源已经完成 `SourceAccount.adopt`；公共组件只停止监听并提示成功，
/// 不负责关闭页面。真实失败用抛出错误表达，公共组件会保留当前网页并给出重试入口。
enum SourceWebLoginOutcome: Sendable {
    /// 证据还不足以证明登录成功，继续观察网页。
    case pending

    /// 来源已完成凭证与资料的落盘并发布登录。
    case authenticated
}
