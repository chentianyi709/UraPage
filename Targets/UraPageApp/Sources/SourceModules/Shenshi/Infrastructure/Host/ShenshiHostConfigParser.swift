import Foundation

/// 绅士 Host 配置解析：只处理发布页的 `config.json`。
///
/// 配置结构固定为 `sites[].name / sites[].url`；这里不解析 HTML，也不猜测缺省值。
/// 地址统一归一化成 `https://域名/`，保留 JSON 顺序；去重由公共
/// `SourceHostSelectionResolver` 按完整地址完成。
enum ShenshiHostConfigParser {
    /// 从配置 JSON 生成候选线路；没有可用 https 地址时抛 `emptyHostList`。
    static func candidates(from data: Data) throws -> [SourceHostCandidate] {
        let config: Config
        do {
            config = try JSONDecoder().decode(Config.self, from: data)
        } catch {
            throw ShenshiHostResolutionError.invalidBootstrapConfig
        }

        let candidates = config.sites.enumerated().compactMap { index, site -> SourceHostCandidate? in
            // 配置里是完整 https 地址；这里只取 host 并固定成站点根地址。
            guard let host = site.url.host() else {
                return nil
            }

            var components = URLComponents()
            components.scheme = "https"
            components.host = host
            components.path = "/"
            guard let baseURL = components.url else {
                return nil
            }

            return SourceHostCandidate(
                baseURL: baseURL,
                title: site.name ?? "线路\(index + 1)",
            )
        }

        guard !candidates.isEmpty else {
            throw ShenshiHostResolutionError.emptyHostList
        }

        return candidates
    }

    /// 发布页配置的最小结构；其它字段（probePath／note 等）与 App 无关，不参与解码。
    private struct Config: Decodable {
        struct Site: Decodable {
            let name: String?
            let url: URL
        }

        let sites: [Site]
    }
}
