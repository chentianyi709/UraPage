import SwiftUI

/// 把进程级设置 owner 安装到环境：App 入口安装一次，根页面与 App 级 Sheet 通过环境继承。
///
/// 自定义 Environment 会随展示边界继承（Sheet 不需要重复安装）；安装内容只有这一个定义，
/// 避免在 `AppShellView` 里逐键复制。`preferredColorScheme` 的作用域不跨 presentation，
/// 由 `AppShellView` 在 Sheet 内容上单独应用。
struct AppSettingsEnvironment: ViewModifier {
    let appearanceSettings: AppearanceSettingsStore
    let imageCacheSettings: ImageCacheSettingsStore
    let readingHistorySettings: ReadingHistorySettingsStore
    let downloadSettings: DownloadSettingsStore

    func body(content: Content) -> some View {
        content
            .environment(\.appearanceSettingsStorage, appearanceSettings)
            .environment(\.hidesComicCardSubtitles, appearanceSettings.hidesComicCardSubtitles)
            .environment(\.imageCacheSettingsStorage, imageCacheSettings)
            .environment(\.readingHistorySettingsStorage, readingHistorySettings)
            .environment(\.downloadSettingsStorage, downloadSettings)
    }
}
