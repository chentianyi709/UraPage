import SwiftUI

/// 禁漫体验根视图：固定 TabBar 容器。
///
/// Tab 结构、栈承载与选择绑定由公共 `SourceTabContainer` 统一处理；
/// 本源只负责把每个 Tab 映射到页面（`JMComicTabRoot`）。
struct JMComicRootView: View {
    let experience: SourceExperience

    /// 本源 Tab 访问规则；禁漫允许匿名浏览，固定公开。
    let accessPolicy: SourceAccessPolicy<JMComicTab>

    /// 本源列表筛选登记：首页分区标题写入、分类页消费；随本次激活的根视图存在，
    /// 切源后随体验重建，不会把上一次的待消费筛选带回来。
    @State private var listFilterHandoff = JMComicListFilterHandoff()

    var body: some View {
        SourceTabContainer(
            navigation: experience.navigation,
            accessRequirement: accessPolicy.tab,
        ) { tab in
            JMComicTabRootContent(tab: tab)
        }
        .environment(\.jmComicListFilterHandoffStorage, listFilterHandoff)
    }
}
