import Foundation
import SwiftSoup

/// 从绅士网页资料页读取 App 展示需要的最小账号资料。
enum ShenshiAccountProfileHTMLParser {
    /// 解析资料页；页面仍是登录页时返回 `nil`（尚未登录）。
    ///
    /// 未登录访问资料页会被重定向到登录页，只有确认是登录页才表示“还没登录”；
    /// 其它解析失败是真实页面异常，必须抛出，不能当作未登录继续等待。
    static func parseProfilePage(_ html: String) throws -> ShenshiAccountProfile? {
        do {
            let document = try SwiftSoup.parse(html)
            guard let nicknameInput = try document.select("input[name=user_nicename]").first() else {
                // 资料字段缺失时才看登录页标记：有的站点会在所有页面保留隐藏登录表单，
                // 只要资料字段存在就仍按已登录资料页解析。
                let loginMarkers = try document.select("form#login_form, a[href*=users-check_login.html]")
                if !loginMarkers.isEmpty {
                    return nil
                }
                throw ShenshiAPIError.invalidResponse
            }

            let displayName = try nicknameInput.attr("value").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !displayName.isEmpty else {
                throw ShenshiAPIError.invalidResponse
            }

            let pageUsername = try document.select("input[name=user_login]")
                .first()
                .map { try $0.attr("value").trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""

            return ShenshiAccountProfile(
                username: pageUsername.isEmpty ? displayName : pageUsername,
                displayName: displayName,
            )
        } catch let error as ShenshiAPIError {
            throw error
        } catch {
            throw ShenshiAPIError.invalidResponse
        }
    }
}
