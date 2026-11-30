import SwiftUI

/// 来源 UI 组合：每个来源在 App 内唯一的体验装配点。
///
/// 契约覆盖体验根视图、本源 destination 构建与跨来源跳转解析；
/// 跨源身份映射（浏览 route）随对应业务页面一起加入。
/// 体验对象、图片会话与切源关闭顺序由宿主统一持有，来源不再实现体验类型。
@MainActor
protocol SourceExperienceModule {
    associatedtype Services: ComicSourceRuntime
    associatedtype Tab: SourceTabValue & CaseIterable & Identifiable where Tab.ID == Tab
    associatedtype Route: SourceDetailRoute
    associatedtype Root: View
    associatedtype Destination: View
    associatedtype SettingsSheet: View

    /// 本源拥有固定的 Services；构造时不发起业务网络请求。
    init()

    /// 公共组合边界根据该 key 安装本源 Services，三个页面入口不会漏装。
    var servicesKey: WritableKeyPath<EnvironmentValues, Services?> { get }

    /// 来源展示信息与固定 Tab 定义都由 Module 提供。
    var descriptor: SourceDescriptor { get }

    /// 本源页面使用的稳定 Services；注册项从此取得 Catalog 的同一份能力视图。
    var services: Services { get }

    /// 本源账号访问事实；用于根页面按登录态着色。匿名来源显式返回 `nil`。
    var accountAccess: (any SourceAccessProvider)? { get }

    /// 构建体验根视图（TabBar 容器）；构造时不发起网络请求。
    func makeRoot(experience: SourceExperience) -> Root

    /// 本源访问策略：Tab 根与二级页共用一份声明。
    ///
    /// 默认公开；需要登录的来源返回 `SourceAccessPolicy(tab:route:)`，
    /// 本源内默认要求不同的入口（例如本地书架）只在 `tab` 闭包里列例外。
    /// 离线页面由 `SourceDetailRoute.usesLocalAssetsOnly` 自动放行，与此无关。
    var accessPolicy: SourceAccessPolicy<Tab> { get }

    /// 构建本源 route 对应的页面（含跨来源 push 进来的本源 route）。
    ///
    /// 只返回本源内容；Services、展示信息、账号事实与图片会话由公共边界安装，
    /// 访问门禁也由公共 `destination(for:)` 统一套上，来源不重复接线。
    func makeDestination(for route: Route) -> Destination

    /// 构建本源设置弹窗内容；由 App 级 sheet 路由在最外层呈现（§8.3）。
    ///
    /// 来源只提供自己的分页与内容，「通用设置」由公共 `SourceSettingsSheet` 固定追加在最后。
    func makeSettingsSheet() -> SettingsSheet

    /// 把公共跳转目标解析成本源 typed route（跨来源跳转用）。
    ///
    /// 只返回本源路由；`AnySourceRoute` 容器由 `SourcePlugin` 统一包装，来源不接触擦除类型。
    func resolve(_ link: SourceLink) throws -> Route

    /// 把一条收藏的检索维度还原成本源的列表页路由。
    ///
    /// 公共层不认识 payload 的结构，只有来源知道自己存了什么；解码失败代表收藏来自旧版本或已损坏。
    func resolve(_ bookmark: Bookmark) throws -> Route
}

extension SourceExperienceModule {
    /// 默认 Tab 取 `Tab.allCases` 的第一个；顺序由来源自己的枚举声明。
    var defaultTab: Tab {
        guard let first = Tab.allCases.first else {
            preconditionFailure("来源 Tab 为空：\(descriptor.sourceID.rawValue)")
        }

        return first
    }

    /// 未声明时本源所有页面公开；需要登录的来源覆盖 `accessPolicy`。
    var accessPolicy: SourceAccessPolicy<Tab> {
        .publicContent
    }

    /// 体验根安装公共依赖与本次激活的图片、章节服务；来源只负责 Tab 壳与本源页面。
    ///
    /// 账号访问事实安装到根环境（供根页面头像着色），并在根激活时触发一次静默恢复，
    /// 让公开入口也能反映登录态；恢复任务由账号 owner 去重，重复触发不重复读取。
    func root(experience: SourceExperience) -> some View {
        makeRoot(experience: experience)
            .environment(servicesKey, services)
            .environment(
                \.sourceRuntimeStorage,
                SourceRuntimeEnvironment(
                    descriptor: descriptor,
                    accountAccess: accountAccess,
                    chapterContent: services.chapterContentService(),
                ),
            )
            .environment(\.browsingImageServiceStorage, experience.browsingImages)
            .environment(\.browsingImageScopeStorage, experience.resources.browsingImageScope)
            .environment(\.readerSessionScopeStorage, experience.resources.readerSessions)
            .task {
                await accountAccess?.ensureRestored()
            }
    }

    /// 二级页与设置各持有自己的图片画质快照，不继承发起方来源的服务。
    ///
    /// 门禁放在公共边界，规则只有两条：离线页面只读本机资产，直接放行；
    /// 其余页面沿用来源声明一次的统一要求。来源不写门禁代码，
    /// 跨来源 push 与本源 push 也不会走出两套规则。
    func destination(for route: Route) -> some View {
        SourceAccessGate(requirement: route.usesLocalAssetsOnly ? .publicContent : accessPolicy.route) {
            makeDestination(for: route)
        }
        .modifier(SourcePageEnvironment(module: self))
    }

    /// 把擦除后的路由按本源 typed route 解包并构建页面。
    ///
    /// 来源自己负责解包，宿主与 Plugin 不接触具体 `Route` 类型；
    /// 宿主只会按 `sourceID` 把本源路由交给本源 Module，类型不匹配属于装配错误。
    func destination(for route: AnySourceRoute) -> AnyView {
        guard let typedRoute = route.routeValue as? Route else {
            preconditionFailure("来源路由与 Module 不匹配：\(route)")
        }

        return AnyView(destination(for: typedRoute))
    }

    func settingsSheet() -> some View {
        makeSettingsSheet()
            .modifier(SourcePageEnvironment(module: self))
    }

    /// 默认实现：详情目标且身份属于本源时构造本源路由；书签收藏交给来源自己的解码实现；否则拒绝。
    ///
    /// 详情语义各来源一致，因此共用一份实现；新增跳转语义时在这里加 case，
    /// 需要额外校验或特殊页面的来源可以自行实现本方法覆盖。
    func resolve(_ link: SourceLink) throws -> Route {
        switch link {
        case let .detail(route):
            guard route.identity.sourceID == services.sourceID, !route.identity.comicID.isEmpty else {
                throw ComicSourceError.invalidIdentity
            }

            return Route.detail(route)

        case let .bookmark(bookmark):
            guard bookmark.sourceID == services.sourceID else {
                throw ComicSourceError.invalidIdentity
            }

            return try resolve(bookmark)
        }
    }
}

/// 安装本源依赖，并让轻量图片解析会话随页面身份保持稳定。
/// 初始化只读取本地画质快照，不启动网络；图片工作域由体验或弹窗 owner 持有。
private struct SourcePageEnvironment<Module: SourceExperienceModule>: ViewModifier {
    let module: Module
    @State private var images: any ComicImageService

    init(module: Module) {
        self.module = module
        _images = State(initialValue: module.services.makeBrowsingImages())
    }

    func body(content: Content) -> some View {
        content
            .environment(module.servicesKey, module.services)
            .environment(
                \.sourceRuntimeStorage,
                SourceRuntimeEnvironment(
                    descriptor: module.descriptor,
                    accountAccess: module.accountAccess,
                    chapterContent: module.services.chapterContentService(),
                ),
            )
            .environment(\.browsingImageServiceStorage, images)
    }
}
