import ReerCodable

/// 解码禁漫点赞接口返回的业务结果。
@Decodable
struct JMComicLikeResponseDTO: Decodable, ReerCodableDelegate {
    /// 服务端业务状态；`success` 表示点赞成功。
    let status: String

    /// 服务端返回的展示消息。
    let msg: String
}

/// 保存禁漫点赞接口确认后的业务结果。
struct JMComicLikeResult: Sendable {
    /// 服务端是否确认点赞成功。
    let succeeded: Bool

    /// 服务端返回的展示消息；失败时可能为空。
    let message: String
}
