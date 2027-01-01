import Foundation

/// One cancellable refresh per provider. A slow CLI cannot delay other providers.
@MainActor
final class SubscriptionQuotaService {
    typealias Fetch = (AgentSource, QuotaAccess) async -> QuotaSnapshot?
    private weak var state: AppState?
    private let fetch: Fetch
    private var polling: Task<Void, Never>?
    private var pending: [AgentSource: Task<Void, Never>] = [:]
    private var lastFetch: [AgentSource: Date] = [:]

    init(state: AppState, fetch: Fetch? = nil) {
        self.state = state
        let client = QuotaClient()
        self.fetch = fetch ?? { provider, access in await client.load(provider, access: access) }
    }

    func start() {
        guard polling == nil else { return }
        refreshNow(force: true)
        polling = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 90_000_000_000) } catch { return }
                guard let self else { return }
                self.refreshNow(force: false)
            }
        }
    }

    func stop() {
        polling?.cancel()
        polling = nil
        pending.values.forEach { $0.cancel() }
        pending.removeAll()
        state?.isRefreshingQuota = false
    }

    func refreshNow(force: Bool) {
        for provider in AppState.quotaProviders { refresh(provider, force: force) }
    }

    func accessChanged(for provider: AgentSource) {
        pending.removeValue(forKey: provider)?.cancel()
        state?.isRefreshingQuota = !pending.isEmpty
        refresh(provider, force: true)
    }

    private func refresh(_ provider: AgentSource, force: Bool) {
        guard let state, pending[provider] == nil else { return }
        let access = state.quotaAccess(for: provider)
        guard access.remote || access.local else { return }
        if !force, let previous = lastFetch[provider], Date().timeIntervalSince(previous) < 25 { return }
        state.isRefreshingQuota = true
        pending[provider] = Task(priority: .utility) { [weak self, fetch] in
            guard !Task.isCancelled else { return }
            let result = await fetch(provider, access)
            guard let self, !Task.isCancelled else { return }
            self.pending[provider] = nil
            self.lastFetch[provider] = Date()
            guard let state = self.state else { return }
            state.isRefreshingQuota = !self.pending.isEmpty
            guard access == state.quotaAccess(for: provider) else { return }
            state.updateSubscription(provider, snapshot: result)
        }
    }
}
