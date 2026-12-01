import SwiftUI

/// 通用设置「阅读历史」分区：保留时间档位。
struct GeneralReadingHistorySection: View {
    @Environment(\.readingHistorySettings) private var readingHistorySettings

    /// 设置页的清理 owner；未创建完成时清除入口保持禁用。
    let cleanup: GeneralCleanupModel?

    @State private var showsClearReadingHistoryConfirmation = false

    var body: some View {
        Section {
            // 保留时间：标题 + 当前档位，下面一条 30 天～不限制 的滑块（与旧项目同形）。
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("阅读历史保留时间")

                        Text("低于当前周期时会立即清理过期历史")
                            .font(.caption)
                            .foregroundStyle(Color.textSecondary)
                    }

                    Spacer(minLength: 16)

                    Text(readingHistorySettings.retention.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                }

                Slider(
                    value: retentionSliderBinding,
                    in: 0 ... Double(max(ReadingHistoryRetention.allCases.count - 1, 0)),
                    step: 1,
                ) {
                    Text("阅读历史保留时间")
                } minimumValueLabel: {
                    Text(ReadingHistoryRetention.allCases.first?.title ?? "")
                        .font(.caption)
                        .foregroundStyle(Color.textSecondary)
                } maximumValueLabel: {
                    Text(ReadingHistoryRetention.allCases.last?.title ?? "")
                        .font(.caption)
                        .foregroundStyle(Color.textSecondary)
                }
                .tint(Color.brandPrimary)
            }
            CleanupActionRow(
                title: cleanup?.isClearingReadingHistory == true ? "正在清除阅读记录..." : "清除全部阅读记录",
                detail: "会同时清除各作品已保存的继续阅读进度。",
                isDisabled: cleanup?.isClearingData ?? true,
            ) {
                showsClearReadingHistoryConfirmation = true
            }
            .alert(isPresented: $showsClearReadingHistoryConfirmation) {
                cleanupConfirmation(
                    title: "清除全部阅读记录？",
                    message: "将清除全部阅读历史，以及各作品已保存的继续阅读进度。",
                ) {
                    Task { await cleanup?.clearReadingHistory() }
                }
            }

        } header: {
            Text("阅读历史")
        }
    }

    /// 滑块按档位下标取值；拖动即写回 owner（缩短时长时 owner 会立即清理过期历史）。
    private var retentionSliderBinding: Binding<Double> {
        Binding(
            get: {
                Double(ReadingHistoryRetention.allCases.firstIndex(of: readingHistorySettings.retention) ?? 0)
            },
            set: { newValue in
                let index = Int(newValue.rounded())
                guard ReadingHistoryRetention.allCases.indices.contains(index) else { return }

                readingHistorySettings.select(ReadingHistoryRetention.allCases[index])
            },
        )
    }
}
