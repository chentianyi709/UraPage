import Foundation

/// 绅士 Host 发现：按配置顺序读取发布页的 `config.json`，返回第一份成功解析的候选地址。
///
/// 只读取 JSON 配置，不解析发布页 HTML；第一份失败后才会尝试下一份。
/// 绅士没有代码内置兜底，全部配置都失败即抛错。
/// 只负责发现，不缓存、不选择、不保存偏好——这些由 `SourceHostProvider` 完成。
struct ShenshiHostDiscovery: Sendable {
    /// 按配置顺序尝试配置文件，任意一个成功即停止。
    func discoverCandidates() async throws -> [SourceHostCandidate] {
        var lastFailure: ShenshiHostResolutionError?

        for configURL in ShenshiConfiguration.Host.bootstrapConfigURLs {
            try Task.checkCancellation()

            do {
                let data = try await SourceBootstrapLoader.shared.data(from: configURL)
                let candidates = try ShenshiHostConfigParser.candidates(from: data)
                AppLogger.debug("Host 配置解析成功，count=\(candidates.count)", category: "Shenshi.Host")
                return candidates
            } catch {
                // 跨边界取消可能是 Alamofire 的取消错误，必须用公共判定。
                if SourceNetworkErrorMapper.isCancellation(error) {
                    throw CancellationError()
                }

                if let failure = error as? ShenshiHostResolutionError {
                    lastFailure = failure
                }

                AppLogger.warning(
                    "Host 配置不可用，继续下一个，host=\(configURL.host() ?? "?")，errorType=\(String(reflecting: type(of: error)))",
                    category: "Shenshi.Host",
                )
            }
        }

        throw lastFailure ?? ShenshiHostResolutionError.invalidBootstrapResponse
    }
}
