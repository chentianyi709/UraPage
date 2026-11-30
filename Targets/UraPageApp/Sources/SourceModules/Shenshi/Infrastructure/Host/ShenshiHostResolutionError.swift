import Foundation

/// 绅士 Host 配置解析失败的原因。
enum ShenshiHostResolutionError: Error {
    /// 所有配置均请求失败、返回重定向，或响应为空。
    case invalidBootstrapResponse

    /// 配置 JSON 无法解码，或结构不符合 `sites[].url` 约定。
    case invalidBootstrapConfig

    /// 配置里没有包含任何可转换为 https 地址的线路。
    case emptyHostList
}
