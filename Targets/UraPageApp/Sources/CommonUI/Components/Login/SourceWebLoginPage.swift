import SwiftUI
import WebKit

/// 公共网页登录页：打开来源声明的网页，把页面证据交给来源验证，成功后停止监听。
///
/// 组件只负责 WebView 生命周期、临时存储、导航边界、加载进度、证据合并与失败重试；
/// 不解析来源凭证，也不假设凭证一定是 Cookie。来源通过 `prepare` 给出上下文、
/// `configuration` 提取 WebView 配置、`verify` 判断证据并完成落盘。
///
/// 登录页销毁后临时站点状态随之丢弃；重试会重新准备并重建 WebView。
struct SourceWebLoginPage<Context: Sendable>: View {
    private let sourceName: String
    private let prepare: @MainActor () async throws -> Context
    private let configuration: @MainActor (Context) -> SourceWebLoginConfiguration
    private let verify: @MainActor (Context, SourceWebLoginEvidence) async throws -> SourceWebLoginOutcome
    private let showsCancelButton: Bool

    @Environment(\.dismiss) private var dismiss

    @State private var context: Context?
    @State private var webConfiguration: SourceWebLoginConfiguration?
    @State private var dataStore: WKWebsiteDataStore?
    @State private var preparationFailure: String?
    @State private var webFailure: String?
    @State private var verificationFailure: String?
    @State private var attempt = 0
    @State private var lastEvidence: SourceWebLoginEvidence?
    @State private var verifyTask: Task<Void, Never>?
    @State private var didComplete = false

    init(
        sourceName: String,
        prepare: @escaping @MainActor () async throws -> Context,
        configuration: @escaping @MainActor (Context) -> SourceWebLoginConfiguration,
        verify: @escaping @MainActor (Context, SourceWebLoginEvidence) async throws -> SourceWebLoginOutcome,
        showsCancelButton: Bool = false,
    ) {
        self.sourceName = sourceName
        self.prepare = prepare
        self.configuration = configuration
        self.verify = verify
        self.showsCancelButton = showsCancelButton
    }

    var body: some View {
        ZStack {
            Color.pageBackground.ignoresSafeArea()
            content
        }
        .task(id: attempt) {
            await prepareForAttempt()
        }
        .onDisappear {
            verifyTask?.cancel()
            verifyTask = nil
        }
        .presentationDetents([.large])
        .presentationBackground(Color.pageBackground)
        .presentationDragIndicator(.visible)
        .overlay(alignment: .topTrailing) {
            if showsCancelButton {
                cancelButton
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let webConfiguration, let dataStore {
            ZStack {
                SourceWebLoginWebView(
                    configuration: webConfiguration,
                    dataStore: dataStore,
                    onEvidence: handleEvidence,
                    onLoadFailure: { webFailure = $0 },
                )
                .ignoresSafeArea()
                .id(attempt)
                .overlay {
                    if let webFailure {
                        webLoadFailure(webFailure)
                    }
                }
            }
            // 网页铺到页面底边，但提示条挂在未忽略安全区的外层，仍避开 TabBar 与 Home Indicator。
            .overlay(alignment: .bottom) {
                verificationBanner
            }
        } else if let preparationFailure {
            LoadErrorView(
                title: "\(sourceName)登录页打开失败",
                message: preparationFailure,
                retryTitle: "重试",
                onRetry: restart,
            )
        } else {
            ProgressView()
        }
    }

    /// 浮在网页上的取消入口，供门禁弹窗使用；设置分页使用弹窗自己的关闭按钮。
    private var cancelButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.textPrimary)
                .frame(width: 36, height: 36)
                .background {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .overlay {
                            Circle()
                                .stroke(Color.divider, lineWidth: 0.5)
                        }
                }
        }
        .buttonStyle(.plain)
        .padding(.top, 12)
        .padding(.trailing, 16)
        .accessibilityLabel("关闭\(sourceName)登录")
    }

    /// 网页里的登录已完成但验证请求失败：保留网页，给出就地重试与关闭提示的入口。
    @ViewBuilder
    private var verificationBanner: some View {
        if let verificationFailure {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Color.warning)

                Text(verificationFailure)
                    .font(.footnote)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 8)

                Button("重试") {
                    retryVerification()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button {
                    self.verificationFailure = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.textSecondary)
                        .frame(width: 28, height: 28)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭错误提示")
            }
            .padding(12)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.surface)
                    .shadow(color: .black.opacity(0.08), radius: 16, x: 0, y: 6)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    /// 网页加载失败：盖住空白 WebView，给出可操作的重试入口。
    private func webLoadFailure(_ message: String) -> some View {
        ZStack {
            Color.pageBackground.ignoresSafeArea()

            LoadErrorView(
                title: "登录页加载失败",
                message: message,
                retryTitle: "重新加载",
                onRetry: restart,
            )
        }
    }

    /// 准备登录上下文与一次性存储；重试时从干净的站点登录态开始。
    private func prepareForAttempt() async {
        context = nil
        webConfiguration = nil
        dataStore = .nonPersistent()
        preparationFailure = nil
        webFailure = nil
        verificationFailure = nil
        lastEvidence = nil
        didComplete = false
        verifyTask?.cancel()
        verifyTask = nil

        do {
            let prepared = try await prepare()
            try Task.checkCancellation()
            context = prepared
            webConfiguration = configuration(prepared)
        } catch is CancellationError {
            // 页面已离开或重试；不需要错误提示。
        } catch {
            preparationFailure = Self.preparationMessage(for: error)
        }
    }

    /// 重新准备上下文并重建 WebView；同时取消仍在进行的验证。
    private func restart() {
        context = nil
        webConfiguration = nil
        dataStore = nil
        preparationFailure = nil
        webFailure = nil
        verificationFailure = nil
        lastEvidence = nil
        didComplete = false
        verifyTask?.cancel()
        verifyTask = nil
        attempt += 1
    }

    /// 证据变化时尝试验证；访客 Cookie 也会触发，未登录就继续等用户在网页里操作。
    private func handleEvidence(_ evidence: SourceWebLoginEvidence) {
        guard !didComplete, let context else {
            return
        }
        guard evidence != lastEvidence else {
            return
        }

        lastEvidence = evidence
        verificationFailure = nil
        runVerification(context: context, evidence: evidence)
    }

    /// 用同一份证据重试验证，不重新加载网页。
    private func retryVerification() {
        guard let context, let lastEvidence else {
            return
        }

        verificationFailure = nil
        runVerification(context: context, evidence: lastEvidence)
    }

    private func runVerification(context: Context, evidence: SourceWebLoginEvidence) {
        verifyTask?.cancel()
        verifyTask = Task { @MainActor in
            do {
                let outcome = try await verify(context, evidence)
                switch outcome {
                case .pending:
                    break

                case .authenticated:
                    // 来源可能已经发布登录并让本页消失；成功提示仍应送达。
                    guard !didComplete else { return }

                    didComplete = true
                    ToastCenter.shared.show("登录成功", type: .success)
                }
            } catch is CancellationError {
                // 页面关闭、重试或证据再次变化：由新的验证任务接手。
            } catch {
                guard !Task.isCancelled else { return }

                verificationFailure = Self.verificationMessage(for: error)
                AppLogger.warning(
                    "网页登录验证失败，errorType=\(String(reflecting: type(of: error)))",
                    category: "SourceWebLogin",
                )
            }
        }
    }

    /// 登录页准备失败文案：只按公共错误语义给出可操作提示。
    private static func preparationMessage(for error: any Error) -> String {
        switch SourceLoadDisplayError(error) {
        case .networkUnavailable:
            "网络连接失败，请检查网络后重试"
        case .timedOut:
            "登录页请求超时，请稍后重试"
        case .rateLimited:
            "请求过于频繁，请稍后重试"
        case .authenticationRequired, .unavailable:
            "登录页打开失败，请稍后重试"
        }
    }

    /// 验证失败文案：保留网页内容，提示重新验证。
    private static func verificationMessage(for error: any Error) -> String {
        switch SourceLoadDisplayError(error) {
        case .authenticationRequired:
            "登录验证未通过，请确认已在网页中完成登录后重试"
        case .networkUnavailable:
            "网络连接失败，请检查网络后重试"
        case .timedOut:
            "登录验证超时，请稍后重试"
        case .rateLimited:
            "请求过于频繁，请稍后重试"
        case .unavailable:
            "登录验证失败，请稍后重试"
        }
    }
}
