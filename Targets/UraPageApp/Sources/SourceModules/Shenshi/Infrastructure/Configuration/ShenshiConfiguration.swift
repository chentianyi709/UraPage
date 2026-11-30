import Foundation

/// 绅士来源的固定协议常量与持久化标识符。
///
/// 绅士当前只有 Host 发布页与账号资料 key；可变状态与远端响应由各自 owner 管理。
enum ShenshiConfiguration {
    /// Host 配置文件的固定尝试顺序。
    enum Host {
        /// 用于发现当前业务 Host；前一个失败后才会尝试下一个。
        ///
        /// 发布页的线路清单以 `config.json` 为准（页面 HTML 只是同一份配置的渲染结果，
        /// 不再解析）；`.com` 失败时改读 `.net`，不设第三个备用站。
        static let bootstrapConfigURLs = [
            URL(string: "https://wnacglink.com/config.json")!,
            URL(string: "https://wnacglink.net/config.json")!,
        ]
    }

    /// 绅士本地持久化 Key；Bundle Identifier 前缀由 `AppIdentifierNamespace` 生成，
    /// 版本段写在各 key 字符串里。
    enum Storage {
        /// 上次登录成功后用于页面展示的非敏感账号资料。
        static let accountProfile = AppIdentifierNamespace.make("v1.account-profile.shenshi")
    }
}
