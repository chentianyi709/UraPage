import Foundation
import Observation
import SwiftUI

/// 通用设置里图片缓存分区的 owner（用户可变上限 + 运行期查询）。
///
/// 上限：读写持久化值（档位见 `BrowsingImageConfiguration` 的最小/最大/默认），
/// 并在共享图片缓存 owner 上立即生效——只约束浏览图片，阅读页缓存不受此上限约束。
/// 占用与清除覆盖两份独立磁盘缓存（浏览图片＋阅读页章节图），委托给各自的 owner
/// （同步磁盘 IO 由它们离开调用方执行器）。这里只保留状态与字节数，展示文案与格式化由页面负责。
@MainActor
@Observable
final class ImageCacheSettingsStore {
    /// 当前磁盘缓存上限（字节）。
    private(set) var diskSizeLimitBytes: Int

    /// 当前占用状态（浏览图片缓存＋阅读页缓存）；页面据此显示大小或加载／失败图标。
    private(set) var diskUsageState: StorageUsageState = .loading

    /// 正在清除缓存：期间禁用清除按钮。
    private(set) var isClearing = false

    /// 占用读取代次；只允许最后一次发起的结果回写，避免清除前后的并发读取把旧大小盖回来。
    @ObservationIgnored private var usageGeneration = 0

    @ObservationIgnored private let userDefaults = UserDefaults.standard
    @ObservationIgnored private let imageStore: BrowsingImageStore
    @ObservationIgnored private let readerCache: ReaderImageCacheStore

    init(imageStore: BrowsingImageStore, readerCache: ReaderImageCacheStore) {
        self.imageStore = imageStore
        self.readerCache = readerCache
        let limit: Int = userDefaults.storedValue(
            forKey: AppConfiguration.Storage.imageCacheDiskSizeLimit,
            default: BrowsingImageConfiguration.defaultDiskSizeLimit,
        )
        diskSizeLimitBytes = limit
        // 启动即用持久化上限覆盖 owner 的默认值。
        imageStore.setDiskSizeLimit(bytes: limit)
    }

    /// 选择磁盘缓存上限：写回持久化值，并在图片缓存 owner 上生效。
    func selectDiskSizeLimit(bytes: Int) {
        diskSizeLimitBytes = bytes
        userDefaults.set(bytes, forKey: AppConfiguration.Storage.imageCacheDiskSizeLimit)
        imageStore.setDiskSizeLimit(bytes: bytes)
    }

    /// 读取当前占用（两份磁盘缓存之和）；页面出现与清除完成后调用。
    ///
    /// 读取期间保留上一次的值，避免刷新时闪一下加载图标；
    /// 只回写最后一次发起的结果，旧读取不能覆盖清除后的新大小。
    func refreshUsage() async {
        usageGeneration &+= 1
        let generation = usageGeneration

        do {
            // 浏览图片与阅读页章节图分属两份磁盘缓存，都计入「图片缓存」。
            async let browsingBytes = imageStore.totalDiskSize()
            async let readerBytes = readerCache.totalDiskSize()
            let (browsing, reader) = try await (browsingBytes, readerBytes)
            guard generation == usageGeneration, !Task.isCancelled else { return }

            diskUsageState = .available(bytes: browsing + reader)
        } catch {
            guard generation == usageGeneration, !Task.isCancelled else { return }

            AppLogger.warning("图片缓存占用读取失败", category: "App.Settings")
            diskUsageState = .failed
        }
    }

    /// 清空两份磁盘缓存并刷新占用，返回是否全部成功（失败的提示由页面负责）。
    ///
    /// 两份缓存是独立存储：分别尝试清除，一份失败不能让另一份跳过；只要有一份失败就返回 `false`。
    /// 无论成功失败都刷新占用，展示清除后的真实大小。
    @discardableResult
    func clearCache() async -> Bool {
        isClearing = true
        defer {
            isClearing = false
        }

        // 先作废清除前发起的占用读取，避免旧结果在清除过程中短暂回写旧大小。
        usageGeneration &+= 1

        var succeeded = true
        do {
            try await imageStore.clearDiskCache()
        } catch {
            succeeded = false
            AppLogger.warning("浏览图片缓存清除失败", category: "App.Settings")
        }
        do {
            try await readerCache.clearDiskCache()
        } catch {
            succeeded = false
            AppLogger.warning("阅读页缓存清除失败", category: "App.Settings")
        }

        await refreshUsage()
        return succeeded
    }
}

extension EnvironmentValues {
    /// 通用设置的图片缓存 owner 存储槽；写入用 `\.imageCacheSettingsStorage`（写入路径先读缺省，缺省必须可读）。
    @Entry var imageCacheSettingsStorage: ImageCacheSettingsStore?

    /// 读取入口：由 App 根视图安装，通用设置页读取，未安装即暴露装配错误。
    var imageCacheSettings: ImageCacheSettingsStore {
        guard let imageCacheSettingsStorage else {
            preconditionFailure("imageCacheSettings 未安装：读取通用设置必须位于 App 根边界内")
        }

        return imageCacheSettingsStorage
    }
}
