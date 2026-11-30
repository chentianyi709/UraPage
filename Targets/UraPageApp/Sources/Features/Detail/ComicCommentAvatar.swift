import SwiftUI

/// 评论头像；没有引用或引用不可用时显示占位。
struct ComicCommentAvatar: View {
    let reference: ComicImageReference?
    let size: CGFloat

    var body: some View {
        Group {
            if let reference {
                ComicImageView(
                    reference: reference,
                    targetSize: CGSize(width: size, height: size),
                )
            } else {
                Circle()
                    .fill(Color.surfaceElevated)
                    .overlay {
                        Image(systemName: "person.fill")
                            .font(.system(size: size * 0.44, weight: .semibold))
                            .foregroundStyle(Color.iconSecondary)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
    }
}
