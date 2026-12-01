import Foundation
import Observation
import SwiftUI

/// 通用设置里图片缓存分区的 owner（用户可变上限 + 运行期查询）。
///
/// 浏览图片与阅读页章节图共用一份磁盘缓存（`ImageDiskCacheStore`），因此上限、
/// 占用与清除都只针对这一份：两份缓存合计不超过同一个额度。
/// 同步磁盘 IO 由 `ImageDiskCacheStore` 离开调用方执行器；这里只保留状态与字节数，
/// 展示文案与格式化由页面负责。
@MainActor
@Observable
final class ImageCacheSettingsStore {
    /// 当前磁盘缓存上限（字节）。
    private(set) var diskSizeLimitBytes: Int

    /// 当前占用状态（共享磁盘缓存的合计占用）；页面据此显示大小或加载／失败图标。
    private(set) var diskUsageState: StorageUsageState = .loading

    /// 正在清除缓存：期间禁用清除按钮。
    private(set) var isClearing = false

    /// 占用读取代次；只允许最后一次发起的结果回写，避免清除前后的并发读取把旧大小盖回来。
    @ObservationIgnored private var usageGeneration = 0

    @ObservationIgnored private let userDefaults = UserDefaults.standard
    @ObservationIgnored private let diskCache: ImageDiskCacheStore

    init(diskCache: ImageDiskCacheStore) {
        self.diskCache = diskCache
        let limit: Int = userDefaults.storedValue(
            forKey: AppConfiguration.Storage.imageCacheDiskSizeLimit,
            default: ImageDiskCacheStore.defaultSizeLimit,
        )
        diskSizeLimitBytes = limit
        // 启动即用持久化值覆盖磁盘后端的默认值。
        diskCache.setSizeLimit(bytes: limit)
    }

    /// 选择磁盘缓存上限：写回持久化值并在共享磁盘上生效；调小后立即按新上限回收一次。
    func selectDiskSizeLimit(bytes: Int) {
        diskSizeLimitBytes = bytes
        userDefaults.set(bytes, forKey: AppConfiguration.Storage.imageCacheDiskSizeLimit)
        diskCache.setSizeLimit(bytes: bytes)

        // 改小上限后不等下一次写入就回收，避免设置页占用迟迟不降。
        Task {
            do {
                try await diskCache.removeOverSizeLimit()
            } catch {
                AppLogger.warning("图片缓存超限回收失败", category: "App.Settings")
            }
            await refreshUsage()
        }
    }

    /// 读取当前占用（共享磁盘缓存的合计占用）；页面出现与清除完成后调用。
    ///
    /// 读取期间保留上一次的值，避免刷新时闪一下加载图标；
    /// 只回写最后一次发起的结果，旧读取不能覆盖清除后的新大小。
    func refreshUsage() async {
        usageGeneration &+= 1
        let generation = usageGeneration

        do {
            // 浏览图片与阅读页章节图共用一份磁盘，「图片缓存」就是这个目录的占用。
            let bytes = try await diskCache.totalSize()
            guard generation == usageGeneration, !Task.isCancelled else { return }

            diskUsageState = .available(bytes: bytes)
        } catch {
            guard generation == usageGeneration, !Task.isCancelled else { return }

            AppLogger.warning("图片缓存占用读取失败", category: "App.Settings")
            diskUsageState = .failed
        }
    }

    /// 清空共享磁盘缓存并刷新占用，返回是否成功（失败的提示由页面负责）。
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
            try await diskCache.removeAll()
        } catch {
            succeeded = false
            AppLogger.warning("图片缓存清除失败", category: "App.Settings")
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
