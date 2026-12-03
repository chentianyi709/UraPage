import SwiftUI
import UIKit
import WebKit

/// 公共网页登录 WebView：临时存储、UA、同域导航、进度线，以及 Cookie／响应头证据输出。
///
/// Cookie 与主框架／同域子框架响应头都只是原始证据，具体凭证形态由来源决定；
/// 组件不读取 localStorage、不解析登录字段，也不发起验证请求。
struct SourceWebLoginWebView: UIViewRepresentable {
    /// 来源声明的登录页、UA 与允许域名。
    let configuration: SourceWebLoginConfiguration

    /// 登录期间使用的一次性存储；页面销毁后站点登录态随之丢弃。
    let dataStore: WKWebsiteDataStore

    /// 页面地址、响应头与 Cookie 的合并快照；由登录页判断是否拿去验证。
    let onEvidence: @MainActor (SourceWebLoginEvidence) -> Void

    /// 网页本身加载失败（断网、线路不可用）时通知登录页显示重试入口。
    let onLoadFailure: @MainActor (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            allowedHosts: configuration.allowedHosts,
            dataStore: dataStore,
            onEvidence: onEvidence,
            onLoadFailure: onLoadFailure,
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        // 配置必须在创建 WKWebView 之前完成：初始化时会复制配置，之后再改不会生效。
        let userContentController = WKUserContentController()
        userContentController.add(context.coordinator, name: Coordinator.readyHandlerName)
        userContentController.addUserScript(
            WKUserScript(
                source: """
                document.addEventListener('DOMContentLoaded', function () {
                    window.webkit.messageHandlers.\(Coordinator.readyHandlerName).postMessage(0);
                }, { once: true });
                """,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true,
            ),
        )

        let webConfiguration = WKWebViewConfiguration()
        webConfiguration.websiteDataStore = dataStore
        webConfiguration.userContentController = userContentController

        let webView = SourceWebLoginWKWebView(frame: .zero, configuration: webConfiguration)
        webView.customUserAgent = configuration.userAgent
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        // 顶部按安全区避开导航栏、底部不避让 TabBar 与 Home Indicator，网页铺到页面底边。
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.topEdgeEffect.style = .soft
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        // 固定定位的网页背景可能画出视图边界，裁到内容区，避免给导航栏染色。
        webView.clipsToBounds = true
        webView.scrollView.clipsToBounds = true

        // 进度线挂在 WebView 的 safe area 顶部（导航栏正下方），不参与 SwiftUI 布局。
        let progressBar = SourceWebLoginProgressBarView()
        progressBar.translatesAutoresizingMaskIntoConstraints = false
        webView.addSubview(progressBar)
        NSLayoutConstraint.activate([
            progressBar.topAnchor.constraint(equalTo: webView.safeAreaLayoutGuide.topAnchor),
            progressBar.leadingAnchor.constraint(equalTo: webView.leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: webView.trailingAnchor),
            progressBar.heightAnchor.constraint(equalToConstant: 2),
        ])
        context.coordinator.attach(progressBar: progressBar)

        dataStore.httpCookieStore.add(context.coordinator)
        context.coordinator.attach(to: webView)
        webView.load(URLRequest(url: configuration.loginURL))
        return webView
    }

    func updateUIView(_: WKWebView, context _: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(
            forName: Coordinator.readyHandlerName,
        )
        uiView.stopLoading()
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
        coordinator.invalidate()
    }

    /// 监听导航、加载进度、Cookie 与响应头；只允许在来源声明的 https 域名内停留。
    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver,
        WKScriptMessageHandler {
        /// HTML 解析完成的消息名；`makeUIView` 注入脚本、`dismantleUIView` 移除处理器都使用它。
        static let readyHandlerName = "sourceWebLoginDocumentReady"

        /// 单次登录最多保留的导航响应数，避免长会话无限增长。
        private static let responseLimit = 32

        private let allowedHosts: [String]
        private let dataStore: WKWebsiteDataStore
        private let onEvidence: @MainActor (SourceWebLoginEvidence) -> Void
        private let onLoadFailure: @MainActor (String) -> Void
        private weak var webView: WKWebView?
        private var progressBar: SourceWebLoginProgressBarView?
        private var evidenceTask: Task<Void, Never>?
        private var progressObservation: NSKeyValueObservation?
        private var responses: [SourceWebLoginHTTPResponse] = []

        /// 当前是否在加载；由导航回调维护，KVO 只提供进度值。
        private var isLoading = false

        init(
            allowedHosts: [String],
            dataStore: WKWebsiteDataStore,
            onEvidence: @escaping @MainActor (SourceWebLoginEvidence) -> Void,
            onLoadFailure: @escaping @MainActor (String) -> Void,
        ) {
            self.allowedHosts = allowedHosts
            self.dataStore = dataStore
            self.onEvidence = onEvidence
            self.onLoadFailure = onLoadFailure
        }

        /// 接上 WebView 内的进度线；由 `makeUIView` 在创建后调用。
        func attach(progressBar: SourceWebLoginProgressBarView) {
            self.progressBar = progressBar
        }

        /// 观察 `estimatedProgress`，让进度线在加载过程中连续前进。
        ///
        /// KVO 回调不在主 actor 上，也不直接读 `WKWebView`；只把进度值送回主 actor，
        /// 进行状态由导航回调维护。
        func attach(to webView: WKWebView) {
            self.webView = webView
            progressObservation = webView.observe(\.estimatedProgress, options: [.new]) {
                [weak self] _, change in
                guard let progress = change.newValue else { return }

                Task { @MainActor in
                    guard let self else { return }

                    self.showProgress(progress, visible: self.isLoading)
                }
            }
        }

        /// 停止观察并取消待执行的证据读取；由 `dismantleUIView` 调用。
        func invalidate() {
            evidenceTask?.cancel()
            evidenceTask = nil
            progressObservation?.invalidate()
            progressObservation = nil
            dataStore.httpCookieStore.remove(self)
            webView = nil
        }

        func cookiesDidChange(in _: WKHTTPCookieStore) {
            scheduleEvidenceReport(delay: .milliseconds(250))
        }

        /// HTML 解析完成：进度线立即收尾，站点残余的统计／广告资源不再占用进度。
        ///
        /// 初始空文档也会触发这个脚本，必须按真实页面地址过滤，避免加载刚开始就收尾。
        func userContentController(_: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == Self.readyHandlerName,
                  let url = message.webView?.url,
                  Self.isAllowed(url, hosts: allowedHosts)
            else {
                return
            }

            isLoading = false
            showProgress(1, visible: false)
            // 有的页面在 didFinish 前就完成登录；尽早交给来源验证，证据未变时登录页会去重。
            scheduleEvidenceReport(delay: .milliseconds(150))
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation _: WKNavigation!) {
            isLoading = true
            showProgress(webView.estimatedProgress, visible: true)
        }

        func webView(_ webView: WKWebView, didFinish _: WKNavigation!) {
            isLoading = false
            showProgress(webView.estimatedProgress, visible: false)
            scheduleEvidenceReport(delay: .zero)
        }

        /// 只允许 https 且与来源声明域名相同或是其子域的导航。
        ///
        /// 进度只跟随主框架：站外 iframe／广告被取消时不能把正在加载的主页面算作完成。
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void,
        ) {
            let isMainFrame = navigationAction.targetFrame?.isMainFrame ?? true

            guard let url = navigationAction.request.url else {
                if isMainFrame {
                    finishLoading(webView)
                }
                decisionHandler(.cancel)
                return
            }

            if Self.isAllowed(url, hosts: allowedHosts) {
                decisionHandler(.allow)
                return
            }

            // 网页里的站外链接交给系统浏览器，避免 WebView 里点了没有任何反应。
            if isMainFrame, navigationAction.navigationType == .linkActivated {
                openExternally(url)
            }
            // 主框架取消后不会再有导航回调，进度线在这里收尾。
            if isMainFrame {
                finishLoading(webView)
            }
            decisionHandler(.cancel)
        }

        /// 记录同域导航响应，供来源读取可能承载凭证的响应头。
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void,
        ) {
            if let response = navigationResponse.response as? HTTPURLResponse {
                record(response, isForMainFrame: navigationResponse.isForMainFrame)
            }
            decisionHandler(.allow)
        }

        /// 同站 `target="_blank"` 链接在当前 WebView 打开；站外链接交系统浏览器。
        ///
        /// 不实现这个回调时，`targetFrame == nil` 的链接会被放行但没有新窗口承接，
        /// 点击看起来没有任何反应。
        func webView(
            _ webView: WKWebView,
            createWebViewWith _: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures _: WKWindowFeatures,
        ) -> WKWebView? {
            guard let url = navigationAction.request.url else {
                return nil
            }

            if Self.isAllowed(url, hosts: allowedHosts) {
                webView.load(navigationAction.request)
            } else if navigationAction.navigationType == .linkActivated {
                openExternally(url)
            }
            return nil
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation _: WKNavigation!,
            withError error: any Error,
        ) {
            finishLoading(webView)
            reportFailure(error)
        }

        func webView(_ webView: WKWebView, didFail _: WKNavigation!, withError error: any Error) {
            finishLoading(webView)
            reportFailure(error)
        }

        /// 更新 WebView 顶部进度线；加载结束或失败时隐藏。
        private func showProgress(_ progress: Double, visible: Bool) {
            progressBar?.progress = progress
            progressBar?.isHidden = !visible
        }

        private func finishLoading(_ webView: WKWebView) {
            isLoading = false
            showProgress(webView.estimatedProgress, visible: false)
        }

        /// 合并短时间内的连续 Cookie 写入，再读取一次完整证据。
        ///
        /// `didFinish` 与 `DOMContentLoaded` 也会触发；证据完全相同时由登录页去重，
        /// 因此这里不做额外判断。
        private func scheduleEvidenceReport(delay: Duration) {
            evidenceTask?.cancel()
            evidenceTask = Task { @MainActor [weak self] in
                if delay > .zero {
                    try? await Task.sleep(for: delay)
                }
                guard !Task.isCancelled, let self else { return }

                let cookies = await Self.readCookies(for: allowedHosts, in: dataStore)
                guard !Task.isCancelled else { return }

                onEvidence(
                    SourceWebLoginEvidence(
                        pageURL: webView?.url,
                        responses: responses,
                        cookies: cookies,
                    ),
                )
            }
        }

        /// 记录一次同域导航响应；响应头键统一小写，`Set-Cookie` 由 Cookie 快照单独提供。
        private func record(_ response: HTTPURLResponse, isForMainFrame: Bool) {
            guard let url = response.url, Self.isAllowed(url, hosts: allowedHosts) else {
                return
            }

            var headerFields: [String: String] = [:]
            for (key, value) in response.allHeaderFields {
                let name = String(describing: key).lowercased()
                guard name != "set-cookie" else { continue }

                headerFields[name] = String(describing: value)
            }

            let snapshot = SourceWebLoginHTTPResponse(
                url: url,
                statusCode: response.statusCode,
                isForMainFrame: isForMainFrame,
                headerFields: headerFields,
            )
            guard !responses.contains(snapshot) else { return }

            responses.append(snapshot)
            if responses.count > Self.responseLimit {
                responses.removeFirst(responses.count - Self.responseLimit)
            }
        }

        /// 忽略导航被取消（重定向、页面替换）与策略改变这种正常中断，其余失败交给页面显示重试。
        private func reportFailure(_ error: any Error) {
            let nsError = error as NSError
            if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
                return
            }
            if nsError.domain == "WebKitErrorDomain", nsError.code == 102 {
                return
            }

            AppLogger.warning(
                "网页登录页加载失败，code=\(nsError.code)",
                category: "SourceWebLogin",
            )
            onLoadFailure("网页加载失败，请检查网络后重试。")
        }

        /// 站外 http(s)、邮件与电话链接交系统处理；其它未知 scheme 不打开。
        private func openExternally(_ url: URL) {
            switch url.scheme?.lowercased() {
            case "http", "https", "mailto", "tel":
                UIApplication.shared.open(url)
            default:
                break
            }
        }

        private static func readCookies(
            for allowedHosts: [String],
            in dataStore: WKWebsiteDataStore,
        ) async -> [SourceWebLoginCookie] {
            let cookies: [HTTPCookie] = await withCheckedContinuation { continuation in
                dataStore.httpCookieStore.getAllCookies { cookies in
                    continuation.resume(returning: cookies)
                }
            }

            let now = Date()
            return cookies
                .filter { cookie in
                    if let expiresDate = cookie.expiresDate, expiresDate <= now {
                        return false
                    }

                    let domain = cookie.domain
                        .lowercased()
                        .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                    guard !domain.isEmpty else { return false }

                    return allowedHosts.contains { allowed in
                        allowed == domain || allowed.hasSuffix(".\(domain)")
                    }
                }
                .map { cookie in
                    SourceWebLoginCookie(
                        name: cookie.name,
                        value: cookie.value,
                        domain: cookie.domain,
                        path: cookie.path,
                        expiresDate: cookie.expiresDate,
                        isSecure: cookie.isSecure,
                    )
                }
                .sorted { lhs, rhs in
                    if lhs.name != rhs.name {
                        return lhs.name < rhs.name
                    }
                    if lhs.domain != rhs.domain {
                        return lhs.domain < rhs.domain
                    }
                    if lhs.path != rhs.path {
                        return lhs.path < rhs.path
                    }
                    return lhs.value < rhs.value
                }
        }

        private static func isAllowed(_ url: URL, hosts: [String]) -> Bool {
            guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else {
                return false
            }

            return hosts.contains { allowed in
                host == allowed || host.hasSuffix(".\(allowed)")
            }
        }
    }
}

/// 登录 WebView：顶部保留导航栏避让，底部不避让 TabBar 与 Home Indicator。
///
/// 系统的自动内容内边距会同时加入顶部导航栏和底部安全区，底部留白会把网页内容挡在
/// TabBar 上方；登录页需要整页铺到页面底边，因此关闭自动调整，只手动补顶部内边距。
private final class SourceWebLoginWKWebView: WKWebView {
    override func layoutSubviews() {
        super.layoutSubviews()
        applyTopContentInset()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        applyTopContentInset()
    }

    /// 内容从导航栏下开始；只在安全区变化时写入，避免重复调整滚动位置。
    private func applyTopContentInset() {
        let top = safeAreaInsets.top
        guard scrollView.contentInset.top != top else { return }

        scrollView.contentInset.top = top
    }
}

/// WebView 顶部进度线：由 Auto Layout 挂在 WebView 的 safe area 顶部。
final class SourceWebLoginProgressBarView: UIView {
    var progress: Double = 0 {
        didSet { setNeedsDisplay() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        isHidden = true

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
            (view: SourceWebLoginProgressBarView, _) in
            view.setNeedsDisplay()
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_: CGRect) {
        // 导轨中性灰、填充主题色；两者都在绘制时按当前外观解析。
        UIColor(Color.fillNeutral).setFill()
        UIRectFill(bounds)

        UIColor(Color.brandPrimary).setFill()
        let clamped = min(max(progress, 0), 1)
        UIRectFill(CGRect(
            x: bounds.minX,
            y: bounds.minY,
            width: bounds.width * clamped,
            height: bounds.height,
        ))
    }
}
