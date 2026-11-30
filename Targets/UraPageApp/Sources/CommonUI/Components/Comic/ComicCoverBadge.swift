import SwiftUI

/// 封面左上角的来源状态标签：品牌色胶囊 + 9pt 白色粗体。
///
/// 位置与视觉只有这一份定义；来源只提供文案（例如禁漫「更新」、哔咔「已完成」），
/// 不各自复制胶囊样式或摆放位置。
struct ComicCoverBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(Color.textOnPrimary)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.brandPrimary)
            .clipShape(Capsule())
            .padding([.top, .leading], 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
