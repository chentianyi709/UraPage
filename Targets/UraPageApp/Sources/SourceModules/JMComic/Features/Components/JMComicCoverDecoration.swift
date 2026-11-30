import SwiftUI

/// 禁漫封面装饰：最近更新时在封面左上角显示「更新」。
///
/// 判定与旧版 `jm_v1` 的 `Int.isUpdatedWithin3Days` 一致：按自然日比较（忽略时分秒），
/// 更新时间与今天相差不超过 3 天就显示；未来时间戳同样算作最近更新。
/// 标签位置与视觉由公共 `ComicCoverBadge` 统一；本源只决定何时显示。
struct JMComicCoverDecoration: View {
    /// 最近更新的自然日窗口。
    private static let recentDayWindow = 3

    let item: JMComicListItem

    var body: some View {
        ZStack {
            if Self.isRecent(item.updatedAt) {
                updateMark
            }

            if let updatedAt = item.updatedAt {
                ComicCoverDateText(date: updatedAt)
            }
        }
    }

    private var updateMark: some View {
        ComicCoverBadge(text: "更新")
    }

    /// 更新时间是否落在最近更新的自然日窗口内；来源没有给出时间时（`nil`）不显示。
    static func isRecent(_ updatedAt: Date?) -> Bool {
        guard let updatedAt else {
            return false
        }

        let calendar = Calendar.current
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: updatedAt),
            to: calendar.startOfDay(for: Date()),
        )
        .day ?? 0

        return days <= recentDayWindow
    }
}

extension JMComicListItem: ComicCardPresentable {
    typealias CoverDecoration = JMComicCoverDecoration

    func makeCoverDecoration() -> JMComicCoverDecoration {
        JMComicCoverDecoration(item: self)
    }
}
