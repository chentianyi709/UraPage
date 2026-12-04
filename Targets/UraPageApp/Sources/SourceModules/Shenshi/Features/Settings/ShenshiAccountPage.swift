import SwiftUI

/// 绅士「个人中心」分页：公共 `SourceAccountPage` 骨架 + 本源登录入口与资料内容。
///
/// 绅士内容允许匿名浏览，因此退出登录后不关闭承载本页的弹窗。
struct ShenshiAccountPage: View {
    @Environment(\.shenshiServices) private var services
    @Environment(\.sourceDescriptor) private var descriptor

    var body: some View {
        SourceAccountPage(
            access: services.account.access,
            profile: services.account.profile,
            login: SourceLoginContent {
                ShenshiWebLoginPage()
            },
            logout: { await services.logout() },
        ) { profile in
            SourceAccountProfileHeader(displayName: profile.displayName, usesSurfaceBackground: true) {
                avatar(profile)
            }
        }
    }

    /// 头像：优先当前账号头像；未设置或加载失败时回退来源 Logo。
    ///
    /// 走来源图片管线：相对 locator 按当前线路补全，请求带本源 UA 与 Referer，
    /// 并与其它来源图片共用缓存；加载中和失败都由 Logo 占位。
    @ContentBuilder
    private func avatar(_ profile: ShenshiAccountProfile) -> some View {
        if let avatarLocator = profile.avatarLocator, !avatarLocator.isEmpty {
            ComicImageView(
                reference: ComicImageReference(
                    sourceID: .shenshi,
                    ownerID: "",
                    locator: avatarLocator,
                    purpose: .avatar,
                    variant: nil,
                ),
                targetSize: CGSize(width: 104, height: 104),
            ) { _ in
                SourceLogoView(descriptor.logo, size: 104)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        } else {
            SourceLogoView(descriptor.logo, size: 104)
        }
    }
}
