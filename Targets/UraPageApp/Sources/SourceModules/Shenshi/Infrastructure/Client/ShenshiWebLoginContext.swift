import Foundation

/// 网页登录所需的来源上下文：本次会话绑定的线路、登录页、账号页与移动端 UA。
///
/// 由 `ShenshiSourceClient.webLoginContext()` 一次捕获；WebView 打开登录页，
/// 验证「我的空間」也使用同一份 Base URL 与 UA，避免登录页和校验落到不同线路。
struct ShenshiWebLoginContext: Sendable {
    /// 本次登录页与后续验证共用的线路地址。
    let baseURL: URL

    /// 本源当前线路下的移动版登录页。
    let loginURL: URL

    /// 「我的空間」页：昵称与头像都从这一次响应解析。
    let accountURL: URL

    /// 本源请求使用的移动端 User-Agent。
    let userAgent: String

    /// 公共 WebView 的加载规则：只允许本源 https 域名及裸域。
    var webLoginConfiguration: SourceWebLoginConfiguration {
        var allowedHosts: [String] = []
        // 登录页 host 由 `SourceWebLoginConfiguration` 自动加入；这里只补当前线路的裸域，
        // 因为公开线路使用 www.<name>.shop 而 Cookie 可能落在裸域上。
        if let host = baseURL.host?.lowercased(), host.hasPrefix("www.") {
            allowedHosts.append(String(host.dropFirst(4)))
        }

        return SourceWebLoginConfiguration(
            loginURL: loginURL,
            userAgent: userAgent,
            allowedHosts: allowedHosts,
        )
    }
}
