import SwiftUI

/// 来源 Reader 的公共页面壳：从环境取本源章节入口，交给公共 Reader。
///
/// 在线章节与离线本地资产的选择由 `SourceComicReaderView` 按输入内容模式处理；
/// 来源只声明路由 `.reader(input)`，不再各自复制一个 Reader 包装视图。
struct SourceReaderPage: View {
    @Environment(\.sourceChapterContentService) private var chapterContentService

    let input: ComicReaderInput

    var body: some View {
        SourceComicReaderView(input: input) { identity in
            try await chapterContentService.openChapter(identity)
        }
    }
}
