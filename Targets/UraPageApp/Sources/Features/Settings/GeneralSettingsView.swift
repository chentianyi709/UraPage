import SwiftUI

/// 通用设置（App 级、所有来源一致）：外观、缓存、阅读历史、下载与其他。
///
/// 各分区的展示状态与二次确认由分区自己持有；三个清除入口（图片缓存、下载记录、阅读记录）
/// 与「清理其他数据」共用页面级 `GeneralCleanupModel`，保证同一时间只执行一个删除或扫描。
struct GeneralSettingsView: View {
    @Environment(\.imageCacheSettings) private var imageCacheSettings
    @Environment(\.readingHistorySettings) private var readingHistorySettings
    @Environment(\.readingHistoryStore) private var readingHistoryStore
    @Environment(\.downloadManager) private var downloadManager

    /// 清理动作的页面级 owner；首次展示时创建并读取占用。
    @State private var cleanup: GeneralCleanupModel?

    var body: some View {
        Form {
            GeneralAppearanceSection()
            GeneralCacheLimitSection(cleanup: cleanup)
            GeneralReadingHistorySection(cleanup: cleanup)
            GeneralDownloadSection(cleanup: cleanup)
            GeneralCleanupSection(cleanup: cleanup)
        }
        .task {
            if cleanup == nil {
                cleanup = GeneralCleanupModel(
                    imageCacheSettings: imageCacheSettings,
                    readingHistorySettings: readingHistorySettings,
                    downloadManager: downloadManager,
                    readingHistoryStore: readingHistoryStore,
                )
            }

            await cleanup?.prepare()
        }
    }
}
