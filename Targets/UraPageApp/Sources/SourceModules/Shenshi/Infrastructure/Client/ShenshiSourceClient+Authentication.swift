import Alamofire
import Foundation

extension ShenshiSourceClient {
    /// 网页登录上下文：一次捕获当前线路、登录页、资料页与移动端 UA。
    ///
    /// 站点登录页带滑块拼图验证，只能在真实网页里完成，因此 App 只取地址与 UA，
    /// 不再生成或提交登录表单。验证资料页必须复用同一份上下文，不能重新准备线路。
    func webLoginContext() async throws -> ShenshiWebLoginContext {
        let state = try await preparedState()
        return ShenshiWebLoginContext(
            baseURL: state.baseURL,
            loginURL: state.baseURL.appendingPathComponent("users-login.html"),
            profileURL: state.baseURL.appendingPathComponent("users-profile.html"),
            userAgent: state.userAgent,
        )
    }

    /// 用网页登录得到的 Cookie header 验证会话：能读到资料页才算成功。
    ///
    /// 未登录或访客 Cookie 读取资料页会被重定向到登录页；识别为登录页时返回 `nil`
    /// （尚未登录），其余网络、编码或资料页结构异常照常抛出，不能伪装成“还没登录”。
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
            .request(context.profileURL, method: .get)
            .shenshiParsedTextResponse { html in
                try ShenshiAccountProfileHTMLParser.parseProfilePage(html)
            }

        guard let profile else {
            return nil
        }

        return SourceAuthenticationResult(credential: credential, profile: profile)
    }
}
