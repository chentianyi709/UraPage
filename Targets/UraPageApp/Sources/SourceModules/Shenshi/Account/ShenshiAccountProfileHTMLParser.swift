import Foundation
import SwiftSoup

/// 从绅士「我的空間」页一次读取昵称与头像。
enum ShenshiAccountProfileHTMLParser {
    /// 解析「我的空間」页；页面仍是登录页时返回 `nil`（尚未登录）。
    ///
    /// 昵称在 `.PersonBar .txtBox .name`，头像在 `.PersonBar .photo img`；两处都取自同一份 HTML。
    /// 未登录访问会重定向到登录页，或在页面内给出登录／无权限提示；只有确认是这类页面
    /// 才表示“还没登录”，其它解析失败是真实页面异常，必须抛出，不能当作未登录继续等待。
    /// - Parameter pageURL: 跟随重定向后的最终响应地址，用于识别登录页。
    static func parseUserPage(_ html: String, pageURL: URL) throws -> ShenshiAccountProfile? {
        do {
            // 最终地址明确是登录页时直接判定未登录，不依赖页面文案或可能残留的模板结构。
            if isLoginPageURL(pageURL) {
                return nil
            }

            let document = try SwiftSoup.parse(html)
            if let personBar = try document.select(".PersonBar").first() {
                let displayName = try text(of: personBar, selector: ".txtBox .name")
                guard !displayName.isEmpty else {
                    throw ShenshiAPIError.invalidResponse
                }

                let avatarLocator = try avatarLocator(in: personBar)
                return ShenshiAccountProfile(
                    displayName: displayName,
                    avatarLocator: avatarLocator,
                )
            }

            let loginMarkers = try document.select(
                "form#login_form, a[href*=users-check_login.html], a[href*=users-login.html]",
            )
            let pageText = try document.text()
            if !loginMarkers.isEmpty
                || pageText.contains("您沒有權限")
                || pageText.contains("需要登錄")
                || pageText.contains("需要登录") {
                return nil
            }

            throw ShenshiAPIError.invalidResponse
        } catch let error as ShenshiAPIError {
            throw error
        } catch {
            throw ShenshiAPIError.invalidResponse
        }
    }

    /// 读取指定选择器的纯文本；缺失时返回空串。
    private static func text(of element: Element, selector: String) throws -> String {
        try element.select(selector)
            .first()
            .map { try $0.text().trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
    }

    /// 读取 `.photo` 内第一张头像的原始 `src`；缺失或空地址返回 `nil`。
    ///
    /// 不在这里补全绝对地址：图片管线会按当前线路解析相对 locator，切换线路后仍能命中同一头像。
    private static func avatarLocator(in personBar: Element) throws -> String? {
        for image in try personBar.select(".photo img") {
            let source = try image.attr("src").trimmingCharacters(in: .whitespacesAndNewlines)
            if !source.isEmpty, !source.hasPrefix("data:") {
                return source
            }
        }

        return nil
    }

    /// 最终地址是否为网页登录页；路径按站点当前文件名精确匹配，避免误伤普通页面。
    private static func isLoginPageURL(_ url: URL) -> Bool {
        let fileName = url.lastPathComponent.lowercased()
        return fileName == "users-login.html" || fileName == "users-check_login.html"
    }
}
