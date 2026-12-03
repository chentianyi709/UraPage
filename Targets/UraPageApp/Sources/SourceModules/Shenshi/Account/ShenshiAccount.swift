import Foundation

/// 绅士账号 owner：公共 `SourceAccount` 绑定本源凭证、资料与 Client。
///
/// 站点登录带网页端滑块验证，App 不再自行提交表单：登录在 WebView 里完成后，
/// 由 `ShenshiServices.login(context:evidence:)` 用适用 Cookie 读取资料页验证，再交给账号 owner 落盘。
/// 访问事实与 Client 的 401 收口共享同一实例。
typealias ShenshiAccount = SourceAccount<ShenshiCredential, ShenshiAccountProfile>

extension SourceAccount where Credential == ShenshiCredential, Profile == ShenshiAccountProfile {
    /// 绅士账号 owner：使用本源资料 key，并在凭证变化后让旧 Session 失效。
    convenience init(client: ShenshiSourceClient, access: ShenshiAccountAccessStore) {
        self.init(
            access: access,
            storageKey: ShenshiConfiguration.Storage.accountProfile,
            credentialDidChange: { await client.credentialDidChange() },
        )
    }
}
