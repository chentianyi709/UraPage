import Foundation
import SwiftData

// MARK: - 分页

extension DownloadPersistence {
    /// 一页作品下载聚合：按添加下载页的时间倒序（最新添加的最前）。
    ///
    /// 顺序完全由持久化列保证，视图不再二次排序；暂停、继续、重试、完成都不改变位置。
    /// 只读作品行的聚合投影，不逐作品查章节行。`limit` 是目标条数，由调用方按已加载窗口给出
    /// （页大小定义在 `DownloadManager.summariesPageSize`），避免页面按固定页长循环读取。
    func summariesPage(
        after cursor: DownloadedComicCursor?,
        limit: Int,
    ) throws -> DownloadedComicPage {
        let pageSize = max(limit, 1)
        let sortBy = [
            SortDescriptor(\StoredDownloadWork.addedAt, order: .reverse),
            SortDescriptor(\StoredDownloadWork.sourceID, order: .forward),
            SortDescriptor(\StoredDownloadWork.comicID, order: .forward),
        ]
        var currentCursor = cursor
        var unreadableCount = 0

        while true {
            let descriptor = fetchDescriptor(after: currentCursor, sortBy: sortBy, fetchLimit: pageSize + 1)
            let fetched = try modelContext.fetch(descriptor)
            let works = Array(fetched.prefix(pageSize))
            let items: [DownloadedComicSummary] = works.compactMap { work in
                do {
                    return try makeSummary(work: work)
                } catch {
                    unreadableCount += 1
                    return nil
                }
            }

            // 当前页有可读项就返回；整页不可读时滚到下一页，避免空数组＋非空 cursor 让列表无法继续。
            if !items.isEmpty || fetched.count <= pageSize {
                if unreadableCount > 0 {
                    AppLogger.warning(
                        "下载记录存在无法读取的行，已跳过，count=\(unreadableCount)",
                        category: "App.Download",
                    )
                }
                return DownloadedComicPage(
                    items: items,
                    nextCursor: nextCursor(
                        fetchedCount: fetched.count,
                        lastWork: works.last,
                        pageSize: pageSize,
                    ),
                )
            }

            guard let lastWork = works.last else {
                return DownloadedComicPage(items: [], nextCursor: nil)
            }

            currentCursor = DownloadedComicCursor(
                addedAt: lastWork.addedAt,
                sourceID: lastWork.sourceID,
                comicID: lastWork.comicID,
            )
        }
    }

    /// 读取一页作品行；游标按 addedAt 倒序、来源/作品正序继续。
    private func fetchDescriptor(
        after cursor: DownloadedComicCursor?,
        sortBy: [SortDescriptor<StoredDownloadWork>],
        fetchLimit: Int,
    ) -> FetchDescriptor<StoredDownloadWork> {
        var descriptor: FetchDescriptor<StoredDownloadWork>
        if let cursor {
            let addedAt = cursor.addedAt
            let sourceID = cursor.sourceID
            let comicID = cursor.comicID
            descriptor = FetchDescriptor(
                predicate: #Predicate { work in
                    work.addedAt < addedAt
                        || (work.addedAt == addedAt
                            && (work.sourceID > sourceID
                                || (work.sourceID == sourceID && work.comicID > comicID)))
                },
                sortBy: sortBy,
            )
        } else {
            descriptor = FetchDescriptor(sortBy: sortBy)
        }
        descriptor.fetchLimit = fetchLimit
        return descriptor
    }

    /// 多取一条用于判断是否还有下一页；跳过不可读行不影响游标落在原始行上。
    private func nextCursor(
        fetchedCount: Int,
        lastWork: StoredDownloadWork?,
        pageSize: Int,
    ) -> DownloadedComicCursor? {
        guard fetchedCount > pageSize, let lastWork else { return nil }

        return DownloadedComicCursor(
            addedAt: lastWork.addedAt,
            sourceID: lastWork.sourceID,
            comicID: lastWork.comicID,
        )
    }
}
