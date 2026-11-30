import SwiftUI

/// 顶级评论下的一条回复；比顶级评论更紧凑。
struct ComicCommentReplyRow: View {
    let reply: ComicComment

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            ComicCommentAvatar(reference: reply.avatar, size: 26)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(reply.nickname.isEmpty ? "匿名用户" : reply.nickname)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .lineLimit(1)
                        .layoutPriority(1)

                    // 只有绅士的页面结构带被回复人；其余来源没有这条信息就不显示。
                    if let target = reply.replyTargetName {
                        Text("回复 @\(target)")
                            .font(.caption2)
                            .foregroundStyle(Color.textSecondary)
                            .lineLimit(1)
                    }
                }

                Text(reply.displayContent)
                    .font(.caption)
                    .foregroundStyle(Color.textPrimary)
                    .lineSpacing(2)
                    .textSelection(.enabled)

                if !reply.dateText.isEmpty {
                    Text(reply.dateText)
                        .font(.caption2)
                        .foregroundStyle(Color.textSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(
            Color.pageBackground.opacity(0.6),
            in: RoundedRectangle(cornerRadius: 10),
        )
    }
}
