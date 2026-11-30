import SwiftUI

/// 本源的访问策略：Tab 根页面与二级页共用一份声明，避免两处规则各自维护而漂移。
///
/// 默认公开。需要登录的来源把同一份本源规则用于 `tab` 与 `route`；
/// 离线页面仍由 `SourceDetailRoute.usesLocalAssetsOnly` 自动放行，不需要写进策略。
struct SourceAccessPolicy<Tab> {
    /// Tab 根页面的访问要求；本源内默认要求不同的入口（例如本地书架）在这里列例外。
    let tab: @MainActor @Sendable (Tab) -> SourceAccessRequirement

    /// 二级页的统一访问要求。
    let route: SourceAccessRequirement

    static var publicContent: Self {
        Self(tab: { _ in .publicContent }, route: .publicContent)
    }
}
