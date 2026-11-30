import SwiftUI

/// 评论首屏骨架：与真实卡片同一套头像、名称、正文与底部信息占位。
///
/// 张数按一屏能放下的量给足（八张），避免加载期间屏幕下半截露白；
/// 卡片高度也对齐真实卡片（名称 + 两行正文 + 一行底部信息），
/// 这样数据到了只是内容替换，不会把列表整体往下推。
struct ComicCommentsSkeleton: View {
    /// 一屏约八张，多出的一点点被裁掉，比只给三张更像「内容在路上」。
    private static let cardCount = 8

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(0 ..< Self.cardCount, id: \.self) { _ in
                    card
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .skeletonLoadingEffect()
        }
        // 骨架只是占位，滚动没有意义；避免加载期间把占位卡拖来拖去。
        .scrollDisabled(true)
    }

    private var card: some View {
        HStack(alignment: .top, spacing: 10) {
            SkeletonBlock(width: 38, height: 38, cornerRadius: 19)

            VStack(alignment: .leading, spacing: 8) {
                SkeletonBlock(width: 96, height: 14, cornerRadius: 4)
                SkeletonBlock(height: 12, cornerRadius: 4)
                SkeletonBlock(width: 180, height: 12, cornerRadius: 4)
                SkeletonBlock(width: 72, height: 10, cornerRadius: 4)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.surface)
        }
    }
}
