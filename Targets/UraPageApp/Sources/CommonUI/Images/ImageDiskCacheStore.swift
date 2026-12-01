import Foundation
import Kingfisher
import UIKit

/// 浏览图片与阅读页章节图共用的唯一磁盘缓存。
///
/// 两份缓存各有独立内存（浏览共享内存池、Reader 内存池＋session ownership），
/// 磁盘只有这一份：一个目录、一个容量上限。因此通用设置的占用统计、清除与上限
/// 都直接作用在这里，两份缓存合计不超过同一个额度。
/// 过期策略显式设为 `.never`：磁盘只按容量上限淘汰，不按时间自动过期。
///
/// 由组合根创建一次并长期持有，`BrowsingImageStore` 与 `ReaderImageCacheStore`
/// 都用它构造各自的 `ImageCache`（Kingfisher 的 `ImageCache(memoryStorage:diskStorage:)`）。
@MainActor
final class ImageDiskCacheStore {
    /// 共享磁盘缓存目录名；浏览图片与阅读页图片用同一份目录。
    static let cacheName = "browsing.images.v1"

    /// 共享磁盘上限的默认值（5 GiB）与设置范围；由通用设置 owner 读写。
    static let defaultSizeLimit = 5 * 1024 * 1024 * 1024
    static let minimumSizeLimit = 1 * 1024 * 1024 * 1024
    static let maximumSizeLimit = 10 * 1024 * 1024 * 1024

    /// 固定过期策略：不做时间过期，只按容量上限回收。
    private static let expiration: StorageExpiration = .never

    /// 共享磁盘后端；两个 `ImageCache` 共用同一个实例。
    let storage: DiskStorage.Backend<Data>

    /// 初始上限取共享磁盘默认值，组合根随后用通用设置里持久化的值覆盖。
    init() throws {
        var config = DiskStorage.Config(
            name: Self.cacheName,
            sizeLimit: UInt(Self.defaultSizeLimit),
        )
        config.expiration = Self.expiration
        storage = try DiskStorage.Backend<Data>(config: config)
    }

    /// 用指定内存配置构造缓存；磁盘固定为这一份，避免别处再建第二份磁盘让配额失效。
    nonisolated func makeCache(memory: MemoryStorage.Backend<UIImage>) -> ImageCache {
        ImageCache(memoryStorage: memory, diskStorage: storage)
    }

    /// 当前磁盘占用（字节）；目录枚举是同步 IO，因此离开调用方执行器。
    @concurrent
    func totalSize() async throws -> Int {
        try Int(storage.totalSize())
    }

    /// 清空共享磁盘缓存。
    @concurrent
    func removeAll() async throws {
        try storage.removeAll()
    }

    /// 立即按新上限回收；调小上限后调用，避免要等到下一次写入或进后台才生效。
    @concurrent
    func removeOverSizeLimit() async throws {
        _ = try storage.removeSizeExceededValues()
    }

    /// 更新容量上限；Kingfisher 在后续写入与后台清理时按新上限回收。
    func setSizeLimit(bytes: Int) {
        storage.config.sizeLimit = UInt(bytes)
    }

    /// 清理合并前 Reader 独立目录的残留缓存（纯缓存，不迁移）。
    ///
    /// 合并后 Reader 不再使用该目录；由 App 启动任务在后台执行，避免大目录删除阻塞启动。
    @concurrent
    nonisolated static func removeLegacyReaderCache() async {
        guard let legacy = try? DiskStorage.Backend<Data>(
            config: DiskStorage.Config(
                name: AppConfiguration.ReaderImages.cacheName,
                sizeLimit: 0,
            ),
        ) else { return }

        // 直接删目录本身，避免每次启动都留下一个空的 Reader 缓存目录。
        try? FileManager.default.removeItem(at: legacy.directoryURL)
    }
}
