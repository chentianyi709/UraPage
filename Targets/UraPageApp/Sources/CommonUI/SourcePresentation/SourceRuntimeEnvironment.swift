import SwiftUI

/// 来源页面上下文里与具体来源无关的公共部分：展示信息、账号访问事实与在线章节入口。
///
/// 以前这三项各占一个 Environment key，来源根页面、二级页与设置弹窗三处都要分别安装；
/// 现在合成一个值，公共页面边界只安装一次，来源 `make*` 不再重复接线。
/// 页面图片解析能力（浏览图片服务）仍单独安装：馆藏历史等跨来源页面只替换图片服务，
/// 不构造完整来源上下文。
struct SourceRuntimeEnvironment {
    /// 来源展示信息（名称／Logo／书签维度）。
    let descriptor: SourceDescriptor

    /// 本源账号访问事实；匿名来源为 `nil`。
    let accountAccess: (any SourceAccessProvider)?

    /// 本源在线章节入口；Reader 公共页使用。
    let chapterContent: any SourceChapterContentService
}

extension EnvironmentValues {
    /// 来源页面上下文存储槽；写入用 `\.sourceRuntimeStorage`（写入路径先读缺省，缺省必须可读）。
    @Entry var sourceRuntimeStorage: SourceRuntimeEnvironment?

    /// 读取入口：由来源公共页面边界安装；缺失即装配错误。
    var sourceRuntime: SourceRuntimeEnvironment {
        guard let sourceRuntimeStorage else {
            preconditionFailure("sourceRuntime 未安装：来源页面必须由来源 Module 的公共边界安装")
        }

        return sourceRuntimeStorage
    }

    /// 读取入口：本源在线章节入口；Reader 公共页据此打开章节。
    ///
    /// 离线路由由 `SourceComicReaderView` 按内容模式读取本地下载资产，不使用这个在线入口。
    var sourceChapterContentService: any SourceChapterContentService {
        sourceRuntime.chapterContent
    }
}
