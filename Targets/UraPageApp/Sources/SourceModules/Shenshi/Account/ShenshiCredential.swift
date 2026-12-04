import Foundation

/// 保存绅士后续认证请求需要的会话 Cookie。
///
/// 网页登录成功后站点把认证信息写进 WebView 的 Cookie 存储，Cookie 名带服务端生成的后缀，
/// 不能硬编码；因此凭证保存从存储提取的完整 `Cookie` 请求头，并只在绅士 Session 内使用。
struct ShenshiCredential: Codable, Sendable {
    let cookieHeader: String
}

extension ShenshiCredential {
    /// 从网页登录证据中筛出适用于账号页的 Cookie，并拼成请求头。
    ///
    /// 只保留域名、路径、Secure 与过期时间都匹配目标地址的 Cookie；同名 Cookie 取
    /// 路径更长、域名更具体的一条，避免把登录前的访客值与登录后的会话值一起发送。
    static func cookieHeader(from cookies: [SourceWebLoginCookie], for url: URL) -> String {
        guard let host = url.host?.lowercased() else {
            return ""
        }

        let requestPath = url.path.isEmpty ? "/" : url.path
        let now = Date()
        let matched = cookies
            .filter { cookie in
                if let expiresDate = cookie.expiresDate, expiresDate <= now {
                    return false
                }
                if cookie.isSecure, url.scheme?.lowercased() != "https" {
                    return false
                }

                let domain = cookie.domain
                    .lowercased()
                    .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                guard !domain.isEmpty,
                      host == domain || host.hasSuffix(".\(domain)")
                else {
                    return false
                }

                return pathMatches(requestPath: requestPath, cookiePath: cookie.path)
            }
            .sorted { lhs, rhs in
                if lhs.path.count != rhs.path.count {
                    return lhs.path.count > rhs.path.count
                }
                if lhs.domain.count != rhs.domain.count {
                    return lhs.domain.count > rhs.domain.count
                }
                return lhs.name < rhs.name
            }

        var selected: [String: SourceWebLoginCookie] = [:]
        for cookie in matched where selected[cookie.name] == nil {
            selected[cookie.name] = cookie
        }

        return selected.values
            .sorted { $0.name < $1.name }
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
    }

    /// RFC 6265 路径匹配：完全相同，或请求路径位于 Cookie 目录下。
    private static func pathMatches(requestPath: String, cookiePath: String) -> Bool {
        if cookiePath.isEmpty {
            return requestPath.hasPrefix("/")
        }
        if requestPath == cookiePath {
            return true
        }

        let directory = cookiePath.hasSuffix("/") ? cookiePath : cookiePath + "/"
        return requestPath.hasPrefix(directory)
    }
}

extension SourceCredentialRecord where Value == ShenshiCredential {
    /// 绅士凭证记录。
    static var shenshi: Self {
        Self(sourceID: .shenshi)
    }
}
