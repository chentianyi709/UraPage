import Foundation

/// 绅士账号资料（非敏感，持久化在 `ShenshiConfiguration.Storage.accountProfile`）。
///
/// 登录成功后从「我的空間」页一次解析昵称与头像；头像缺失时页面回退来源 Logo。
struct ShenshiAccountProfile: Codable, Sendable, Equatable {
    /// 「我的空間」页中的昵称。
    let displayName: String

    /// 当前账号头像的原始 locator；未设置头像或解析不到时为 `nil`。
    ///
    /// 保留 HTML 的原始 `src`（通常是相对路径），由图片管线按当前线路补全并附加来源
    /// UA／Referer；不在这里保存绝对地址，避免切换线路后仍请求旧 Host。
    let avatarLocator: String?

    init(displayName: String, avatarLocator: String? = nil) {
        self.displayName = displayName
        self.avatarLocator = avatarLocator
    }
}
