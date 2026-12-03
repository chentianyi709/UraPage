import SwiftUI

/// 绅士未登录时的「个人中心」内容：公共网页登录组件绑定本源线路与验证动作。
///
/// 站点登录页带滑块拼图验证，App 不再自己提交表单。公共组件负责 WebView、临时存储、
/// 进度线与失败重试；本源只提供登录上下文、WebView 配置，以及用 Cookie 验证资料页并落盘。
struct ShenshiWebLoginPage: View {
    @Environment(\.shenshiServices) private var services
    @Environment(\.sourceDescriptor) private var descriptor

    var body: some View {
        SourceWebLoginPage(
            sourceName: descriptor.displayName,
            prepare: {
                try await services.webLoginContext()
            },
            configuration: { context in
                context.webLoginConfiguration
            },
            verify: { context, evidence in
                try await services.login(context: context, evidence: evidence)
            },
        )
    }
}
