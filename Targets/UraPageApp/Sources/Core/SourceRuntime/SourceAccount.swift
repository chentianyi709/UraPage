import Foundation
import Observation

/// 一次已验证登录的产物：要落盘的凭证 + 页面展示资料。
struct SourceAuthenticationResult<Credential: Sendable, Profile: Sendable>: Sendable {
    let credential: Credential
    let profile: Profile
}

/// 来源账号 owner 的公共实现（泛型）：落盘登录产物、发布登录状态、退出。
///
/// 只做三件事：**保存展示资料与凭证、发布访问事实、退出**。登录请求本身由各来源完成
/// （表单提交或网页登录），验证通过后把凭证与资料交给 `adopt(_:)`——账号 owner 不关心
/// 凭证是怎么拿到的，也不保存登录动作。访问事实由 `SourceAccountAccessStore` 发布，
/// 来源把它与 Client 的 401 收口共享同一实例。
///
/// 顺序约定：资料先于登录状态就绪（门禁／账号页切到已登录内容时资料一定可读）；
/// 凭证写入失败则回滚资料，不留半份状态。
@MainActor
@Observable
final class SourceAccount<Credential: Codable & Sendable, Profile: Codable & Sendable> {
    /// 当前展示资料；未登录或资料缺失时为 `nil`。
    private(set) var profile: Profile?

    /// 访问事实（资料与凭证完整性 → 登录状态）。
    let access: SourceAccountAccessStore<Credential>

    @ObservationIgnored private let storageKey: String
    @ObservationIgnored private let userDefaults = UserDefaults.standard

    /// 凭证变化后让来源 Client 失效旧 Session；下次请求按新凭证重建。
    @ObservationIgnored private let credentialDidChange: @MainActor () async -> Void

    /// 登录事务代次：新的登录或退出开始后，旧事务失败时不得回滚资料覆盖新状态。
    @ObservationIgnored private var adoptionGeneration = 0

    init(
        access: SourceAccountAccessStore<Credential>,
        storageKey: String,
        credentialDidChange: @escaping @MainActor () async -> Void,
    ) {
        self.access = access
        self.storageKey = storageKey
        self.credentialDidChange = credentialDidChange
        profile = userDefaults.storedCodable(Profile.self, forKey: storageKey)

        // 资料和凭证共同组成登录状态；清理也由同一账号 owner 关联执行。
        access.configureProfileAvailability {
            [weak self] in self?.profile != nil
        }
        clearProfile: {
            [weak self] in self?.clearProfile()
        }
    }

    /// 用来源已验证的登录产物落盘 → 让旧 Session 失效 → 发布已登录。
    ///
    /// 资料先写入；凭证写入失败时恢复登录前的资料，避免页面显示一份没有凭证支撑的资料。
    /// 只有仍是最后一次登录／退出事务时才允许回滚：并发验证时旧事务失败不能覆盖新资料。
    func adopt(_ authenticated: SourceAuthenticationResult<Credential, Profile>) async throws {
        try Task.checkCancellation()

        adoptionGeneration += 1
        let operationGeneration = adoptionGeneration
        let previousProfile = profile
        let previousStoredProfile = userDefaults.data(forKey: storageKey)

        try userDefaults.setCodable(authenticated.profile, forKey: storageKey)
        profile = authenticated.profile

        do {
            try await access.adopt(
                authenticated.credential,
                beforePublishing: credentialDidChange,
            )
        } catch is CancellationError {
            // 取消代表账号状态已被新的恢复、登录或清理接手；旧事务不能再改资料。
            throw CancellationError()
        } catch {
            guard operationGeneration == adoptionGeneration else {
                // 新的登录或退出已经接管账号状态；旧事务只向上报告失败，不改资料。
                throw error
            }

            if let previousStoredProfile {
                userDefaults.set(previousStoredProfile, forKey: storageKey)
            } else {
                userDefaults.removeObject(forKey: storageKey)
            }
            profile = previousProfile
            throw error
        }
    }

    /// 退出登录：清除凭证与展示资料；返回是否成功（失败提示由页面给出）。
    @discardableResult
    func logout() async -> Bool {
        // 退出一开始就作废旧登录事务，避免它们失败后把资料回滚回来。
        adoptionGeneration += 1

        guard await access.signOut() else {
            return false
        }

        await credentialDidChange()
        return true
    }

    /// 凭证缺失、退出或认证失效时同步删除本源展示资料。
    private func clearProfile() {
        // 账号状态已被外部清理：在途登录事务不能再把旧资料回滚回来。
        adoptionGeneration += 1
        userDefaults.removeObject(forKey: storageKey)
        profile = nil
    }
}
