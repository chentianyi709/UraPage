import SwiftUI

/// 通用设置「其他」分区：无法归入具体分类的维护入口，目前只有「清理其他数据」。
///
/// 三个数据类入口（图片缓存、下载记录、阅读记录）已移到各自分区；
/// 它们与这里的清理共用同一个页面级 `GeneralCleanupModel`，保证同一时间只执行一个删除或扫描。
struct GeneralCleanupSection: View {
    /// 设置页持有的清理 owner；未创建完成时行保持禁用。
    let cleanup: GeneralCleanupModel?

    var body: some View {
        Section {
            CleanupActionRow(
                title: cleanup?.otherDataActionTitle ?? "清理其他数据",
                detail: "清理无法读取的下载记录、阅读记录、无记录的孤立下载资产，以及导出中断残留的临时压缩包；正常数据不会被删除。",
                status: otherDataStatus,
                isDisabled: cleanup?.otherDataDisabled ?? true,
            ) {
                Task { await cleanup?.handleOtherDataTap() }
            }
            .alert(isPresented: cleanupConfirmationBinding) {
                cleanupConfirmation(
                    title: "清理其他数据？",
                    message: cleanup?.otherDataCleanupMessage ?? "",
                    confirmTitle: "清理",
                ) {
                    Task { await cleanup?.cleanOtherData() }
                }
            }
        } header: {
            Text("其他")
        }
    }

    /// 「清理其他数据」的确认状态由 model 持有（检查完成后才置位）。
    private var cleanupConfirmationBinding: Binding<Bool> {
        Binding(
            get: { cleanup?.showsCleanupConfirmation ?? false },
            set: { cleanup?.showsCleanupConfirmation = $0 },
        )
    }

    /// 「清理其他数据」：待检查／检查中／检查失败／无或项数。
    private var otherDataStatus: CleanupRowStatus? {
        guard let cleanup else { return nil }

        switch cleanup.otherDataStatus {
        case .idle:
            return .text("点击检查")

        case .scanning:
            return .loading(accessibilityLabel: "正在检查")

        case .failed:
            return .failed(accessibilityLabel: "检查失败")

        case let .count(total):
            return .text(total == 0 ? "无" : "\(total) 项")
        }
    }
}
