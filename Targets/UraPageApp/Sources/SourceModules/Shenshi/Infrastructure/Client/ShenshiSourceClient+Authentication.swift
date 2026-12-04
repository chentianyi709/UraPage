import Alamofire
import Foundation

extension ShenshiSourceClient {
    /// 网页登录上下文：一次捕获当前线路、登录页、账号页与移动端 UA。
    ///
    /// 站点登录页带滑块拼图验证，只能在真实网页里完成，因此 App 只取地址与 UA，
    /// 不再生成或提交登录表单。验证账号页必须复用同一份上下文，不能重新准备线路。
    func webLoginContext() async throws -> ShenshiWebLoginContext {
        let state = try await preparedState()
        return ShenshiWebLoginContext(
            baseURL: state.baseURL,
            loginURL: state.baseURL.appendingPathComponent("users-login.html"),
            accountURL: state.baseURL.appendingPathComponent("users.html"),
            userAgent: state.userAgent,
        )
    }

    /// 用网页登录得到的 Cookie header 验证会话：能读到「我的空間」才算成功。
    ///
    /// 昵称与头像都从这一次 `users.html` 响应解析；未登录会被重定向到登录／无权限页，
    /// 识别为这类页面时返回 `nil`（尚未登录），其余网络、编码或页面结构异常照常抛出。
    func authenticatedResult(
        context: ShenshiWebLoginContext,
        cookieHeader: String,
    ) async throws -> SourceAuthenticationResult<ShenshiCredential, ShenshiAccountProfile>? {
        let credential = ShenshiCredential(cookieHeader: cookieHeader)
        let session = Self.makeSession(
            baseURL: context.baseURL,
            userAgent: context.userAgent,
            credential: credential,
        )
        let profile = try await session
            .request(context.accountURL, method: .get)
            .shenshiParsedTextResponse { html, finalURL in
                try ShenshiAccountProfileHTMLParser.parseUserPage(
                    html,
                    pageURL: finalURL ?? context.accountURL,
                )
            }

        guard let profile else {
            return nil
        }

        return SourceAuthenticationResult(credential: credential, profile: profile)
    }
}
