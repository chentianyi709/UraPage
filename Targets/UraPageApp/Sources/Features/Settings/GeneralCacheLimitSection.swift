import SwiftUI

/// 通用设置「缓存」分区：图片磁盘缓存上限。
///
/// 浏览图片与阅读页章节图共用一份磁盘，上限作用于两者合计；
/// 滑块拖动中只改本地值，松手才写回 owner。
struct GeneralCacheLimitSection: View {
    @Environment(\.imageCacheSettings) private var imageCacheSettings

    /// 设置页的清理 owner；未创建完成时清除入口保持禁用。
    let cleanup: GeneralCleanupModel?

    /// 滑块拖拽中的本地上限（GB）；松手时才写回 owner，避免拖动过程反复落库。
    @State private var editingLimitGB: Double?

    @State private var showsClearCacheConfirmation = false

    var body: some View {
        Section {
            cacheLimitControl

            CleanupActionRow(
                title: cleanup?.isClearingCache == true ? "正在清除图片缓存..." : "清除图片缓存",
                detail: "清除浏览图片与阅读页章节图，之后按需重新下载。",
                status: cacheStatus,
                isDisabled: cleanup?.isClearingCache ?? true,
            ) {
                showsClearCacheConfirmation = true
            }
            // 确认框挂在自己的行上：`Section` 上挂 `.alert` 不会呈现（点了没有任何反应）。
            .alert(isPresented: $showsClearCacheConfirmation) {
                cleanupConfirmation(
                    title: "清除图片缓存？",
                    message: "将清空浏览图片与阅读页章节图的磁盘缓存，之后浏览或阅读时会按需重新下载。",
                ) {
                    Task { await cleanup?.clearCache() }
                }
            }
        } header: {
            Text("缓存")
        } footer: {
            Text("上限对浏览图片与阅读页缓存合计生效，不含已下载作品。")
        }
    }

    /// 磁盘缓存上限：标题＋说明＋当前档位，下面一条 1–10 GB 滑块（松手写回）。
    private var cacheLimitControl: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("图片磁盘缓存上限")

                    Text("浏览图片与阅读页缓存合计占用")
                        .font(.caption)
                        .foregroundStyle(Color.textSecondary)
                }

                Spacer(minLength: 16)

                // 读绑定值：拖拽中显示本地值，静止时显示 owner 值。
                Text("\(Int(diskSizeLimitGBBinding.wrappedValue)) GB")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
            }

            Slider(
                value: diskSizeLimitGBBinding,
                in: Double(minimumDiskSizeLimitGB) ... Double(maximumDiskSizeLimitGB),
                step: 1,
            ) {
                Text("图片磁盘缓存上限")
            } minimumValueLabel: {
                Text("\(minimumDiskSizeLimitGB)G")
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)
            } maximumValueLabel: {
                Text("\(maximumDiskSizeLimitGB)G")
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)
            } onEditingChanged: { isEditing in
                guard !isEditing, let editingLimitGB else {
                    return
                }

                // 松手写回，然后清掉本地拖拽值，显示回到 owner 的权威值。
                imageCacheSettings
                    .selectDiskSizeLimit(bytes: Int(editingLimitGB) * ByteSizeFormatting.bytesPerGB)
                self.editingLimitGB = nil
            }
            .tint(Color.brandPrimary)
        }
    }

    /// 滑块值：拖拽中用本地值，静止时读 owner（页面不直接读写持久化）。
    private var diskSizeLimitGBBinding: Binding<Double> {
        Binding(
            get: {
                editingLimitGB ??
                    Double(imageCacheSettings.diskSizeLimitBytes / ByteSizeFormatting.bytesPerGB)
            },
            set: { editingLimitGB = $0 },
        )
    }

    /// 图片缓存占用：大小／加载图标／失败图标。
    private var cacheStatus: CleanupRowStatus? {
        guard let cleanup else { return nil }

        return .usage(cleanup.cacheUsageState)
    }

    private var minimumDiskSizeLimitGB: Int {
        ImageDiskCacheStore.minimumSizeLimit / ByteSizeFormatting.bytesPerGB
    }

    private var maximumDiskSizeLimitGB: Int {
        ImageDiskCacheStore.maximumSizeLimit / ByteSizeFormatting.bytesPerGB
    }
}
