import Foundation
import Kingfisher
import UIKit

/// App 进程内唯一的普通图片缓存 owner：一份共享内存池 + 共享磁盘（`ImageDiskCacheStore`）。
///
/// 由 composition root 创建一次并长期持有；页面级 `BrowsingImageScope` 与离线封面
/// 都从它取得同一份内存池，因此非阅读图片的内存总量受固定上限约束（不再每个来源各一份）。
/// 磁盘与阅读页缓存共用一份，容量上限由 `ImageDiskCacheStore` 统一管理；磁盘不按时间过期。
/// App 与来源层都不直接接触 Kingfisher 类型。
/// 作品下载通过稳定缓存身份复用原始图片字节。
@MainActor
final class BrowsingImageStore: BrowsingImageCacheReading {
    /// 共享内存池句柄；浏览工作域与已下载封面共用的唯一入口。
    let memoryPool: ImageMemoryPool

    /// 共享缓存：内存是全局池，磁盘只保存服务器返回的原始数据。
    private let imageCache: ImageCache

    /// 用共享磁盘创建浏览缓存；内存池独立于阅读页缓存。
    init(diskCache: ImageDiskCacheStore) {
        let memoryStorage = MemoryStorage.Backend<UIImage>(
            config: MemoryStorage.Config(
                totalCostLimit: BrowsingImageConfiguration.memoryCostLimit,
                cleanInterval: BrowsingImageConfiguration.memoryCleanInterval,
            ),
        )
        let imageCache = diskCache.makeCache(memory: memoryStorage)
        self.imageCache = imageCache
        memoryPool = ImageMemoryPool(cache: imageCache)
    }

    /// 用共享缓存创建新的页面级图片工作域（共用全局内存池 + 共享磁盘）。
    func makeScope() -> BrowsingImageScope {
        BrowsingImageScope(cache: imageCache)
    }

    /// 查找普通图片缓存中的原始服务器文件；缓存缺失或过期时返回 nil。
    @concurrent
    func cachedOriginalFile(for resource: SourceImageResource) async throws -> URL? {
        guard imageCache.diskStorage.isCached(forKey: resource.cacheKey) else { return nil }

        return imageCache.diskStorage.cacheFileURL(forKey: resource.cacheKey)
    }
}
