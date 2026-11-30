import SwiftUI

/// 绅士体验根视图：固定 TabBar 容器。
///
/// 各 Tab 的导航栈由 `AppNavigationStack` 统一承载，来源只提供根页面。
struct ShenshiRootView: View {
    let experience: SourceExperience

    /// 本源 Tab 访问规则；绅士允许匿名浏览，固定公开。
    let accessPolicy: SourceAccessPolicy<ShenshiTab>

    /// 本源列表筛选登记：首页分区标题写入、更新页消费；随本次激活的根视图存在。
    @State private var listFilterHandoff = ShenshiListFilterHandoff()

    var body: some View {
        SourceTabContainer(
            navigation: experience.navigation,
            accessRequirement: accessPolicy.tab,
        ) { tab in
            ShenshiTabRootContent(tab: tab)
        }
        .environment(\.shenshiListFilterHandoffStorage, listFilterHandoff)
    }
}
