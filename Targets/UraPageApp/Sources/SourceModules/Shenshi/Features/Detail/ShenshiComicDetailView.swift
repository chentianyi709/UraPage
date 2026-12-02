import Foundation
import SwiftUI

/// 绅士详情页：在线详情与下载快照共用公共详情骨架。
///
/// 章节目录来自详情页的章节列表：单章节作品没有列表，合成唯一章节；多章节作品按阅读顺序展示。
/// 发布者、分类与标签作为详情导航值随下载快照一起保存。
struct ShenshiComicDetailView: View {
    @Environment(\.appShell) private var shell
    @Environment(\.shenshiServices) private var services

    let identity: ComicIdentity
    let mode: ComicContentMode

    var body: some View {
        SourceComicDetailPage(
            identity: identity,
            mode: mode,
            loadPresentation: { identity in
                try await Self.loadPresentation(services: services, identity: identity)
            },
            decodeNavigation: { snapshot in
                try snapshot.sourceNavigation(as: ShenshiDownloadedDetailNavigation.self)
            },
            onSelectAuthor: { _, navigation, _, _ in
                if let publisher = navigation?.publisher {
                    shell.navigator.push(ShenshiRoute.publisherComics(publisher))
                }
            },
            onSelectTag: { _, navigation, kind, name in
                switch kind {
                case .category:
                    if let category = navigation?.category {
                        shell.navigator.push(ShenshiRoute.categoryComics(category))
                    }

                case .tag:
                    // 公共层传入的是清理过空白的展示名；解析时标签名已归一化，直接比较即可。
                    guard let tag = navigation?.comicTags.first(where: { $0.name == name }) else { return }

                    shell.navigator.push(ShenshiRoute.tagComics(tag))

                default:
                    break
                }
            },
            copyContentProvider: {
                let url = try await services.detailPageURL(comicID: identity.comicID)
                return ComicDetailCopyResult(
                    content: url.absoluteString,
                    successMessage: "已复制作品链接",
                )
            },
            comments: ComicCommentsProvider(
                loadPage: { _ in
                    try await services.comments(comicID: identity.comicID)
                },
            ),
            onOpenReader: { input in
                shell.navigator.push(ShenshiRoute.reader(input))
            },
            logCategory: "Shenshi.Detail",
            related: { presentation in
                if mode == .online {
                    ComicDetailRelatedContent(comics: presentation.relatedComics) { relatedIdentity in
                        shell.navigator.push(ShenshiRoute.detail(relatedIdentity))
                    }
                } else {
                    EmptyView()
                }
            },
        )
    }

    /// 在线详情映射：章节列表同时用于阅读、下载与章节弹窗。
    ///
    /// 单章节作品没有章节目录，合成唯一章节（章节 ID 等于作品 ID）；多章节作品按阅读顺序排列。
    private static func loadPresentation(
        services: ShenshiServices,
        identity: ComicIdentity,
    ) async throws -> ComicDetailPresentation {
        let sourceDetail = try await services.detail(for: identity)
        let chapters: [DownloadChapterCandidate] = if sourceDetail.chapterLoadFailure {
            []
        } else if sourceDetail.chapters.isEmpty {
            [
                DownloadChapterCandidate(
                    identity: ChapterIdentity(
                        comic: sourceDetail.identity,
                        chapterID: sourceDetail.identity.comicID,
                    ),
                    title: sourceDetail.title,
                    order: 0,
                ),
            ]
        } else {
            sourceDetail.chapters.downloadChapterCandidates(
                identity: \.identity,
                title: \.title,
            )
        }

        let navigation = ShenshiDownloadedDetailNavigation(
            publisher: sourceDetail.publisher,
            category: sourceDetail.category,
            comicTags: sourceDetail.comicTags,
        )
        let snapshot = try DownloadedComicDetailSnapshot(
            detail: sourceDetail,
            sourceNavigationData: JSONEncoder().encode(navigation),
            showsChaptersButton: chapters.count > 1,
        )
        return ComicDetailPresentation(
            detail: snapshot,
            readerChapters: chapters,
            downloadCandidates: chapters,
            chapterPickerChapters: chapters,
            relatedComics: sourceDetail.relatedComics,
            commentCount: sourceDetail.commentCount,
            chapterLoadFailure: sourceDetail.chapterLoadFailure,
        )
    }
}

private struct ShenshiDownloadedDetailNavigation: Codable, Sendable {
    let publisher: ShenshiComicPublisher?
    let category: ShenshiLatestCategory?
    let comicTags: [ShenshiComicTag]
}
