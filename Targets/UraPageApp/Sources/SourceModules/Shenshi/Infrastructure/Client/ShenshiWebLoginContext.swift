import Foundation

/// 网页登录所需的来源上下文：本次会话绑定的线路、登录页、资料页与移动端 UA。
///
/// 由 `ShenshiSourceClient.webLoginContext()` 一次捕获；WebView 打开登录页，
/// 验证资料页也使用同一份 Base URL 与 UA，避免登录页和校验落到不同线路。
struct ShenshiWebLoginContext: Sendable {
    /// 本次登录页与后续验证共用的线路地址。
    let baseURL: URL

    /// 本源当前线路下的移动版登录页。
    let loginURL: URL

    /// 验证登录是否成功的资料页。
    let profileURL: URL

    /// 本源请求使用的移动端 User-Agent。
    let userAgent: String

    /// 公共 WebView 的加载规则：只允许本源 https 域名及裸域。
    var webLoginConfiguration: SourceWebLoginConfiguration {
        var allowedHosts: [String] = []
        if let host = baseURL.host?.lowercased() {
            allowedHosts.append(host)
            // 当前公开线路使用 www.<name>.shop；Cookie 可能落在裸域上。
            if host.hasPrefix("www.") {
                allowedHosts.append(String(host.dropFirst(4)))
            }
        }

        return SourceWebLoginConfiguration(
            loginURL: loginURL,
            userAgent: userAgent,
            allowedHosts: allowedHosts,
        )
    }
}
