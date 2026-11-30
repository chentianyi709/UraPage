import Foundation
import Observation
import SwiftUI

/// 导航日志分类：只记录路由身份与栈深，不记录页面数据。
private let navigationLogCategory = "Navigation"

/// 一个 Tab 的导航栈；`path` 只有它一个 owner（§8.2）。
///
/// 只保存 route identity（`AnySourceRoute`），不保存 ViewModel、DTO、Services 或已加载数据。
/// 切源时实例保留（轻量导航不销毁），页面数据由体验状态负责释放。
@MainActor
@Observable
final class AppRouter {
    private(set) var path: [AnySourceRoute] = []

    /// 暴露给 `NavigationStack(path:)` 的绑定。
    var pathBinding: Binding<[AnySourceRoute]> {
        Binding(
            get: { self.path },
            set: { self.path = $0 },
        )
    }

    /// 追加一个 push 目标。
    func push(_ route: AnySourceRoute) {
        path.append(route)
        AppLogger.debug("push 路由 \(route)，栈深=\(path.count)", category: navigationLogCategory)
    }

    /// 返回上一级；已在根页面时不做任何事。
    func pop() {
        guard !path.isEmpty else {
            return
        }

        path.removeLast()
    }

    /// 返回根页面。
    func popToRoot() {
        guard !path.isEmpty else {
            return
        }

        path.removeAll()
        AppLogger.debug("返回根页面", category: navigationLogCategory)
    }
}
