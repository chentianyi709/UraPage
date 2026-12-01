import SwiftUI

/// 设置页清理入口右侧的状态显示。
enum CleanupRowStatus {
    /// 文本：占用大小、待清理项数或「点击检查」。
    case text(String)

    /// 正在读取或检查：显示加载图标。
    case loading(accessibilityLabel: String)

    /// 读取或检查失败：显示失败图标。
    case failed(accessibilityLabel: String)

    /// 把占用状态映射为右侧展示；大小文案统一走 `ByteSizeFormatting`。
    static func usage(_ usage: StorageUsageState) -> Self {
        switch usage {
        case .loading:
            .loading(accessibilityLabel: "正在计算占用")

        case .failed:
            .failed(accessibilityLabel: "占用读取失败")

        case let .available(bytes):
            .text(ByteSizeFormatting.formatted(bytes))
        }
    }
}

/// 设置页的一行清理入口：破坏性按钮 + 右侧状态 + 下方说明。
///
/// 图片缓存、下载记录、阅读记录与「清理其他数据」共用同一套版式；
/// 二次确认由调用方挂在行上（`Section` 上挂 `.alert` 不会呈现）。
struct CleanupActionRow: View {
    let title: String
    let detail: String
    var status: CleanupRowStatus?
    var isDisabled = false
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(role: .destructive, action: action) {
                HStack(spacing: 12) {
                    Text(title)

                    Spacer()

                    if let status {
                        statusView(status)
                    }
                }
            }
            .disabled(isDisabled)

            Text(detail)
                .font(.caption)
                .foregroundStyle(Color.textSecondary)
        }
    }

    /// 右侧状态：文本按副标题样式，加载与失败只给图标并补无障碍说明。
    @ContentBuilder
    private func statusView(_ status: CleanupRowStatus) -> some View {
        switch status {
        case let .text(value):
            Text(value)
                .font(.subheadline)
                .foregroundStyle(Color.textSecondary)

        case let .loading(accessibilityLabel):
            ProgressView()
                .controlSize(.small)
                .accessibilityLabel(accessibilityLabel)

        case let .failed(accessibilityLabel):
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.subheadline)
                .foregroundStyle(Color.textSecondary)
                .accessibilityLabel(accessibilityLabel)
        }
    }
}

/// 设置页清理入口的统一二次确认：取消按钮走系统默认样式，与书架、搜索页一致。
func cleanupConfirmation(
    title: String,
    message: String,
    confirmTitle: String = "清除",
    action: @escaping () -> Void,
) -> Alert {
    Alert(
        title: Text(title),
        message: Text(message),
        primaryButton: .destructive(Text(confirmTitle), action: action),
        secondaryButton: .cancel(Text("取消")),
    )
}
