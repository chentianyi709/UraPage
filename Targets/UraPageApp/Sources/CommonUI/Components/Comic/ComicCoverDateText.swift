import SwiftUI

/// 封面右下角的相对日期文字。
///
/// 白字 + 深色阴影，避免压在亮色或与文字同色的封面上看不清；格式由
/// `RelativeDateText` 的列表口径统一生成，不出现具体日期。
struct ComicCoverDateText: View {
    let date: Date

    var body: some View {
        Text(RelativeDateText.formatted(date, style: .list))
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(Color.textOnPrimary)
            .shadow(color: .black.opacity(0.6), radius: 2, x: 0, y: 1)
            .padding([.trailing, .bottom], 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}
