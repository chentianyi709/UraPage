import Foundation

/// 哔咔账号 owner：公共 `SourceAccount` 绑定本源凭证、资料与 Client。
///
/// 登录顺序与旧版一致：先用邮箱密码换 Token，再用候选 Token 请求 `users/profile` 验证，
/// **验证通过才落盘**；随后让旧 Session 失效，使下次请求带新 Token 重建。
/// 登录请求由 `BikaServices.login` 完成，账号 owner 只负责落盘与发布。
typealias BikaAccount = SourceAccount<BikaCredential, BikaAccountProfile>

extension SourceAccount where Credential == BikaCredential, Profile == BikaAccountProfile {
    /// 哔咔账号 owner：使用本源资料 key，并在凭证变化后让旧 Session 失效。
    convenience init(client: BikaSourceClient, access: BikaAccountAccessStore) {
        self.init(
            access: access,
            storageKey: BikaConfiguration.Storage.accountProfile,
            credentialDidChange: { await client.credentialDidChange() },
        )
    }
}
