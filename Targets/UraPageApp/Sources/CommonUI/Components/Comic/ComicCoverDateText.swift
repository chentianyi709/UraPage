import SwiftUI

/// 封面右下角的相对日期文字。
///
/// 固定白字 + 深色阴影，避免压在亮色或与文字同色的封面上看不清。
/// 颜色**不跟随深浅色模式**：文字压在与 App 外观无关的封面上，深色模式下若像 `textOnPrimary`
/// 那样翻成近黑，遇到暗封面就完全看不见；阴影同理只为压住亮封面，不按外观切换。
/// 格式由 `RelativeDateText` 的列表口径统一生成，不出现具体日期。
struct ComicCoverDateText: View {
    let date: Date

    var body: some View {
        Text(RelativeDateText.formatted(date, style: .list))
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(Color.white)
            .shadow(color: .black.opacity(0.7), radius: 2, x: 0, y: 1)
            .padding([.trailing, .bottom], 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}
