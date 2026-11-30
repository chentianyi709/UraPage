import SwiftUI

/// 哔咔在 App 内的体验装配点；与 Catalog 使用同一个稳定 `BikaServices`。
@MainActor
struct BikaModule: SourceExperienceModule {
    let services = BikaServices()

    /// 显式声明本源 Tab 类型，供协议关联类型推导（页面与访问策略都使用它）。
    typealias Tab = BikaTab

    var servicesKey: WritableKeyPath<EnvironmentValues, BikaServices?> {
        \.bikaServicesStorage
    }

    /// 来源展示信息；Logo 资源名指向 App Assets。
    var descriptor: SourceDescriptor {
        SourceDescriptor(
            sourceID: services.sourceID,
            displayName: "哔咔漫画",
            logo: .asset("BikaSourceLogo"),
            tagKinds: [.author, .category, .tag],
        )
    }

    /// 哔咔账号访问事实；供根页面头像按登录态着色。
    var accountAccess: (any SourceAccessProvider)? {
        services.account.access
    }

    /// 本源访问策略：Tab 与二级页共用同一份 `BikaAccess` 规则。
    /// 只有本地书架公开，其余 Tab 默认需要登录；新增 Tab 自动继承需要登录。
    var accessPolicy: SourceAccessPolicy<BikaTab> {
        SourceAccessPolicy(
            tab: { tab in BikaAccess.requirement(for: tab, access: services.account.access) },
            route: BikaAccess.protectedRequirement(access: services.account.access),
        )
    }

    /// 体验根视图：通用依赖与体验对象由宿主统一安装，本源只提供 Tab 壳与访问策略。
    func makeRoot(experience: SourceExperience) -> some View {
        BikaRootView(experience: experience, accessPolicy: accessPolicy)
    }

    /// 来源设置弹窗（App 级路由呈现）：分页仍用公共默认（个人中心／漫画源设置＋固定最后的通用设置），
    /// TabBar 上「个人中心」在第一位，打开时默认停在「漫画源设置」；
    /// 「漫画源设置」提供服务器线路，「个人中心」提供真实账号页（未登录＝公共登录表单，已登录＝资料与退出）。
    ///
    /// 本源 Services、展示信息和图片会话由公共组合边界安装；
    /// 图片工作域由 `AppSourceHost` 统一安装。
    func makeSettingsSheet() -> some View {
        standardSourceSettingsSheet {
            BikaSourceSettingsPage()
        } account: {
            BikaAccountPage()
        }
    }

    /// push 目标内容；公共组合边界按本源 key 安装依赖并统一套访问门禁，跨来源 push 同样生效。
    func makeDestination(for route: BikaRoute) -> some View {
        BikaDestinationView(route: route)
    }

    /// 把收藏的书签还原成本源列表页：payload 是本源收藏时编码的 typed 值。
    func resolve(_ bookmark: Bookmark) throws -> BikaRoute {
        switch bookmark.kindID {
        case ComicTagKind.category.id:
            try .categoryComics(bookmark.decoded(BikaComicCategory.self))
        case ComicTagKind.tag.id:
            try .tagComics(bookmark.decoded(String.self))
        case ComicTagKind.author.id:
            try .contributorComics(bookmark.decoded(BikaComicContributor.self))
        default:
            // 本源没有这个维度的列表页（例如来源升级后移除的维度）。
            throw ComicSourceError.invalidIdentity
        }
    }
}
