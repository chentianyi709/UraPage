import SwiftUI

/// 一次来源激活的体验对象：轻量导航、本次激活独占的资源与页面级图片会话。
///
/// 由宿主在切源事务中创建，来源不实现、不持有：公共生命周期只有一份，
/// 来源的会话级状态（例如列表筛选交接）由本源根视图用 `@State` 持有。
/// 切源时先关闭 Reader 会话，再由 App Shell 调用 `shutdown()` 关闭图片工作域。
@MainActor
final class SourceExperience {
    /// App Shell 持有的轻量导航状态（当前 Tab 与各 Tab 的导航栈）；切源时保留。
    let navigation: SourceNavigationState

    /// 本次激活独占的资源（图片工作域、Reader 会话集合）；随体验销毁。
    let resources: ExperienceResources

    /// 本次体验共享的普通图片会话；在组合边界只创建一次。
    let browsingImages: any ComicImageService

    init(
        navigation: SourceNavigationState,
        resources: ExperienceResources,
        browsingImages: any ComicImageService,
    ) {
        self.navigation = navigation
        self.resources = resources
        self.browsingImages = browsingImages
    }

    /// 切源收尾唯一入口：关闭体验独占的图片工作域；共享磁盘与内存池不随体验关闭。
    func shutdown() async {
        await resources.close()
    }
}
