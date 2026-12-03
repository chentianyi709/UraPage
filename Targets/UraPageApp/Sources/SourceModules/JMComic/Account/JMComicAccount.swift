import Foundation

/// 禁漫账号 owner：公共 `SourceAccount` 绑定本源凭证、资料与 Client。
///
/// 登录请求由 `JMComicServices.login` 完成：`/login` 直接返回凭证与展示资料，
/// 验证通过后交给账号 owner 落盘。访问事实与 Client 的 401 收口共享同一实例。
typealias JMComicAccount = SourceAccount<JMComicCredential, JMComicAccountProfile>

extension SourceAccount where Credential == JMComicCredential, Profile == JMComicAccountProfile {
    /// 禁漫账号 owner：使用本源资料 key，并在凭证变化后让旧 Session 失效。
    convenience init(client: JMComicSourceClient, access: JMComicAccountAccessStore) {
        self.init(
            access: access,
            storageKey: JMComicConfiguration.Storage.accountProfile,
            credentialDidChange: { await client.credentialDidChange() },
        )
    }
}
