import Foundation
import SwiftUI

private enum PrefKey {
    static let soundEnabled = "np.soundEnabled"
    static let soundVolume = "np.soundVolume"
    static let soundTheme = "np.soundTheme"
    static let showQuotaRemaining = "np.showQuotaRemaining"
    static let monitorAntigravity = "np.monitorAntigravity"
    static let monitorClaudeLocal = "np.monitorClaudeLocal"
    static let monitorCodexLocal = "np.monitorCodexLocal"
    static let monitorDeepSeek = "np.monitorDeepSeek"
    static let monitorITerm2 = "np.monitorITerm2"
    static let autoPeekOnEvents = "np.autoPeekOnEvents"
    static let hoverExpandDelayMs = "np.hoverExpandDelayMs"
    static let hoverCollapseDelayMs = "np.hoverCollapseDelayMs"
    static let serverPort = "np.serverPort"
    static let budgetTokens5hM = "np.budgetTokens5hM"
    static let budgetTokens7dM = "np.budgetTokens7dM"
}

@MainActor
final class AppState: ObservableObject {
    @Published var isExpanded: Bool = false
    @Published var isPinned: Bool = false
    @Published var showSettings: Bool = false
    @Published var showUsageDetail: Bool = false
    @Published var isRefreshingQuota: Bool = false
    @Published var expandAllTasks: Bool = false

    // Auto-expand 10s countdown progress (1.0 -> 0.0 when active, nil when idle/hovered)
    @Published var autoCollapseProgress: Double? = nil

    // Persisted Preferences
    @Published var soundEnabled: Bool {
        didSet { UserDefaults.standard.set(soundEnabled, forKey: PrefKey.soundEnabled) }
    }
    @Published var soundVolume: Double {
        didSet {
            UserDefaults.standard.set(soundVolume, forKey: PrefKey.soundVolume)
            SoundService.shared.volume = Float(soundVolume)
        }
    }
    @Published var soundTheme: SoundTheme {
        didSet {
            UserDefaults.standard.set(soundTheme.rawValue, forKey: PrefKey.soundTheme)
            SoundService.shared.theme = soundTheme
        }
    }
    @Published var showQuotaRemaining: Bool {
        didSet { UserDefaults.standard.set(showQuotaRemaining, forKey: PrefKey.showQuotaRemaining) }
    }
    @Published var monitorAntigravity: Bool {
        didSet {
            UserDefaults.standard.set(monitorAntigravity, forKey: PrefKey.monitorAntigravity)
            rebuildSessionList()
        }
    }
    @Published var monitorClaudeLocal: Bool {
        didSet {
            UserDefaults.standard.set(monitorClaudeLocal, forKey: PrefKey.monitorClaudeLocal)
            rebuildSessionList()
        }
    }
    @Published var monitorCodexLocal: Bool {
        didSet {
            UserDefaults.standard.set(monitorCodexLocal, forKey: PrefKey.monitorCodexLocal)
            rebuildSessionList()
        }
    }
    @Published var monitorDeepSeek: Bool {
        didSet {
            UserDefaults.standard.set(monitorDeepSeek, forKey: PrefKey.monitorDeepSeek)
            rebuildSessionList()
        }
    }
    @Published var monitorITerm2: Bool {
        didSet {
            UserDefaults.standard.set(monitorITerm2, forKey: PrefKey.monitorITerm2)
            rebuildSessionList()
        }
    }
    @Published var autoPeekOnEvents: Bool {
        didSet { UserDefaults.standard.set(autoPeekOnEvents, forKey: PrefKey.autoPeekOnEvents) }
    }
    @Published var hoverExpandDelayMs: Double {
        didSet { UserDefaults.standard.set(hoverExpandDelayMs, forKey: PrefKey.hoverExpandDelayMs) }
    }
    @Published var hoverCollapseDelayMs: Double {
        didSet { UserDefaults.standard.set(hoverCollapseDelayMs, forKey: PrefKey.hoverCollapseDelayMs) }
    }
    @Published var budgetTokens5hM: Double {
        didSet { UserDefaults.standard.set(budgetTokens5hM, forKey: PrefKey.budgetTokens5hM) }
    }
    @Published var budgetTokens7dM: Double {
        didSet { UserDefaults.standard.set(budgetTokens7dM, forKey: PrefKey.budgetTokens7dM) }
    }
    @Published var serverPort: UInt16 {
        didSet { UserDefaults.standard.set(Int(serverPort), forKey: PrefKey.serverPort) }
    }
    @Published var launchAtLogin: Bool = false

    // Physical notch geometry detected from NSScreen
    @Published var hardwareNotchWidth: CGFloat = 188
    @Published var hardwareNotchHeight: CGFloat = 32
    @Published var hasHardwareNotch: Bool = true

    // Live runtime state (default selectedSessionId = "" so rows start compact)
    @Published var sessions: [AgentSession] = []
    @Published var selectedSessionId: String? = ""
    @Published var pendingApprovals: [PendingApproval] = []
    @Published var selectedApprovalIndex: Int = 0
    @Published var quota: QuotaSnapshot = .initial
    @Published var serverRunning: Bool = false
    @Published var lastToastMessage: String?
    @Published var activePeekEvent: PeekEvent?
    @Published var recentlyCompletedUntil: Date? = nil
    var lastTransitionLog: String = "none"

    // Callback hooked by NotchWindowController to trigger 10s auto-expand & refold
    var onRequestAutoExpand: ((TimeInterval) -> Void)?
    var onRequestQuotaRefresh: (() -> Void)?
    var onRequestQuotaDebouncedRefresh: (() -> Void)?

    // Internal source buckets & transition tracking
    private var approvalResolvers: [String: (ApprovalDecision) -> Void] = [:]
    private var liveAntigravitySessions: [AgentSession] = []
    private var liveClaudeSessions: [AgentSession] = []
    private var liveCodexSessions: [AgentSession] = []
    private var liveDeepSeekSessions: [AgentSession] = []
    private var liveITermSessions: [AgentSession] = []
    private var webhookSessions: [String: AgentSession] = [:]

    private var seenSources: Set<String> = []
    private var previousStates: [String: SessionActivityState] = [:]
    private var previousEventTokens: [String: String] = [:]
    private var previousDoneCounts: [String: Int] = [:]

    private var toastTask: Task<Void, Never>?
    private var peekClearTask: Task<Void, Never>?

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            PrefKey.soundEnabled: true,
            PrefKey.soundVolume: 0.82,
            PrefKey.soundTheme: SoundTheme.retroArcade.rawValue,
            PrefKey.showQuotaRemaining: true,
            PrefKey.monitorAntigravity: true,
            PrefKey.monitorClaudeLocal: true,
            PrefKey.monitorCodexLocal: true,
            PrefKey.monitorDeepSeek: true,
            PrefKey.monitorITerm2: true,
            PrefKey.autoPeekOnEvents: true,
            PrefKey.hoverExpandDelayMs: 65.0,
            PrefKey.hoverCollapseDelayMs: 220.0,
            PrefKey.serverPort: 17890,
            PrefKey.budgetTokens5hM: 2.0,
            PrefKey.budgetTokens7dM: 15.0
        ])

        self.soundEnabled = defaults.bool(forKey: PrefKey.soundEnabled)
        let savedVol = defaults.double(forKey: PrefKey.soundVolume)
        let initialVol = savedVol > 0 ? savedVol : 0.78
        self.soundVolume = initialVol
        SoundService.shared.volume = Float(initialVol)

        let savedThemeRaw = defaults.string(forKey: PrefKey.soundTheme) ?? SoundTheme.retroArcade.rawValue
        let initialTheme = SoundTheme(rawValue: savedThemeRaw) ?? .retroArcade
        self.soundTheme = initialTheme
        SoundService.shared.theme = initialTheme
        self.showQuotaRemaining = defaults.bool(forKey: PrefKey.showQuotaRemaining)

        self.monitorAntigravity = defaults.bool(forKey: PrefKey.monitorAntigravity)
        self.monitorClaudeLocal = defaults.bool(forKey: PrefKey.monitorClaudeLocal)
        self.monitorCodexLocal = defaults.bool(forKey: PrefKey.monitorCodexLocal)
        self.monitorDeepSeek = defaults.bool(forKey: PrefKey.monitorDeepSeek)
        self.monitorITerm2 = defaults.bool(forKey: PrefKey.monitorITerm2)
        self.autoPeekOnEvents = defaults.bool(forKey: PrefKey.autoPeekOnEvents)
        self.hoverExpandDelayMs = defaults.double(forKey: PrefKey.hoverExpandDelayMs)
        self.hoverCollapseDelayMs = defaults.double(forKey: PrefKey.hoverCollapseDelayMs)
        self.budgetTokens5hM = max(0.5, defaults.double(forKey: PrefKey.budgetTokens5hM))
        self.budgetTokens7dM = max(1.0, defaults.double(forKey: PrefKey.budgetTokens7dM))
        let savedPort = defaults.integer(forKey: PrefKey.serverPort)
        self.serverPort = UInt16(clamping: savedPort > 1024 ? savedPort : 17890)
        self.launchAtLogin = LaunchAtLoginService.shared.isEnabled
    }

    var activeSession: AgentSession? {
        if let selected = selectedSessionId {
            if selected.isEmpty { return nil }
            if let found = sessions.first(where: { $0.id == selected }) {
                return found
            }
        }
        return nil
    }

    var activeApproval: PendingApproval? {
        guard !pendingApprovals.isEmpty else { return nil }
        let safeIdx = max(0, min(selectedApprovalIndex, pendingApprovals.count - 1))
        return pendingApprovals[safeIdx]
    }

    /// Count of sessions currently needing human action (approvals OR waiting questions/input)
    var waitingHumanCount: Int {
        let sessionWaitingIds = Set(sessions.filter { $0.state == .waitingApproval }.map(\.id))
        let approvalIds = Set(pendingApprovals.map(\.sessionId))
        return sessionWaitingIds.union(approvalIds).count
    }

    var hasRecentlyCompleted: Bool {
        if let until = recentlyCompletedUntil, until > Date() {
            return true
        }
        return false
    }

    var hasActiveWork: Bool {
        sessions.contains { $0.state == .running || $0.state == .waitingApproval }
            || !pendingApprovals.isEmpty
            || hasRecentlyCompleted
    }

    func rebuildSessionList() {
        var combined: [AgentSession] = []
        combined.append(contentsOf: webhookSessions.values)
        if monitorAntigravity {
            combined.append(contentsOf: liveAntigravitySessions)
        }
        if monitorClaudeLocal {
            let webhookClaudeRawIds = Set(
                webhookSessions.keys
                    .filter { $0.hasPrefix("claude-") }
                    .map { String($0.dropFirst("claude-".count)) }
            )
            let dedupedClaude = liveClaudeSessions.filter { s in
                let rawId = s.id.hasPrefix("cc-local-") ? String(s.id.dropFirst("cc-local-".count)) : s.id
                return !webhookClaudeRawIds.contains(rawId)
            }
            combined.append(contentsOf: dedupedClaude)
        }
        if monitorCodexLocal {
            combined.append(contentsOf: liveCodexSessions)
        }
        if monitorDeepSeek {
            combined.append(contentsOf: liveDeepSeekSessions)
        }
        if monitorITerm2 {
            combined.append(contentsOf: liveITermSessions)
        }

        combined.sort { lhs, rhs in
            let lScore = priorityScore(lhs.state)
            let rScore = priorityScore(rhs.state)
            if lScore != rScore { return lScore > rScore }
            return lhs.updatedAt > rhs.updatedAt
        }

        sessions = combined
        if let sel = selectedSessionId, !sel.isEmpty, !sessions.contains(where: { $0.id == sel }) {
            selectedSessionId = ""
        }
    }

    private func priorityScore(_ state: SessionActivityState) -> Int {
        switch state {
        case .waitingApproval: return 4
        case .running: return 3
        case .idle: return 2
        case .completed: return 1
        case .error: return 1
        }
    }

    // MARK: - Source Updates & Automatic 10s Event Notification

    private func processTransitions(sourceKey: String, updated: [AgentSession]) {
        let isFirstScan = !seenSources.contains(sourceKey)
        seenSources.insert(sourceKey)

        var triggerSession: AgentSession?
        var triggerKind: SessionActivityState?

        for session in updated {
            let prev = previousStates[session.id]
            let prevToken = previousEventTokens[session.id]
            let prevDone = previousDoneCounts[session.id] ?? 0
            previousStates[session.id] = session.state
            if let tok = session.eventToken {
                previousEventTokens[session.id] = tok
            }
            previousDoneCounts[session.id] = session.doneCount

            guard !isFirstScan else { continue }

            let tokenChanged = (session.eventToken != nil && session.eventToken != prevToken)
            let isBrandNewRecent = (prev == nil && Date().timeIntervalSince(session.updatedAt) < 20)

            // 1. Entered "waiting for human" OR new question/approval eventToken -> sound + 10s expand!
            if session.state == .waitingApproval && (prev != .waitingApproval || tokenChanged) {
                triggerSession = session
                triggerKind = .waitingApproval
            }
            // 2. Entered "completed" OR new completed turn eventToken -> sound + 10s expand!
            else if session.state == .completed && (prev == .running || prev == .waitingApproval || (tokenChanged && prevToken != nil) || isBrandNewRecent) {
                if triggerKind != .waitingApproval {
                    triggerSession = session
                    triggerKind = .completed
                }
            }
            // 3. Individual task step finished while running -> subtle step-done chime
            else if session.doneCount > prevDone && prev != nil {
                if soundEnabled { SoundService.shared.playStepDone() }
            }
        }

        if let target = triggerSession, let kind = triggerKind {
            notifySessionEvent(session: target, kind: kind)
        }
    }

    func notifySessionEvent(session: AgentSession, kind: SessionActivityState, duration: TimeInterval = 10.0) {
        selectedSessionId = session.id
        expandAllTasks = false
        lastTransitionLog = "\(kind.rawValue)@\(session.title.prefix(20))[\(session.eventToken ?? "-")]"

        if kind == .waitingApproval {
            if soundEnabled { SoundService.shared.playApprovalRequested() }
            let hint = session.pendingHumanPrompt ?? "需要你的确认或回复"
            triggerAutoExpand(
                icon: "exclamationmark.bubble.fill",
                message: "待你处理 · \(session.title)（\(hint)）",
                accentHex: 0xF59E0B,
                duration: duration
            )
        } else if kind == .completed {
            // Keep the green celebratory pixel animation visible in the notch ears briefly (25s)
            recentlyCompletedUntil = Date().addingTimeInterval(25.0)
            DispatchQueue.main.asyncAfter(deadline: .now() + 25.5) { [weak self] in
                guard let self else { return }
                if let until = self.recentlyCompletedUntil, until <= Date() {
                    self.recentlyCompletedUntil = nil
                }
            }
            if soundEnabled { SoundService.shared.playTaskCompleted() }
            if session.source == .antigravity {
                onRequestQuotaDebouncedRefresh?()
            }
            triggerAutoExpand(
                icon: "checkmark.circle.fill",
                message: "已完成 · \(session.title)",
                accentHex: 0x34D399,
                duration: duration
            )
        }
    }

    func updateAntigravitySessions(_ newSessions: [AgentSession], computedQuota: QuotaSnapshot?) {
        liveAntigravitySessions = newSessions
        if let q = computedQuota {
            quota = q
        }
        rebuildSessionList()
        processTransitions(sourceKey: "antigravity", updated: newSessions)
    }

    func updateClaudeLocalSessions(_ newSessions: [AgentSession]) {
        liveClaudeSessions = newSessions
        rebuildSessionList()
        processTransitions(sourceKey: "claude", updated: newSessions)
    }

    func updateCodexLocalSessions(_ newSessions: [AgentSession]) {
        liveCodexSessions = newSessions
        rebuildSessionList()
        processTransitions(sourceKey: "codex", updated: newSessions)
    }

    func updateDeepSeekSessions(_ newSessions: [AgentSession]) {
        liveDeepSeekSessions = newSessions
        rebuildSessionList()
        processTransitions(sourceKey: "deepseek", updated: newSessions)
    }

    func updateITermSessions(_ newSessions: [AgentSession]) {
        liveITermSessions = newSessions
        rebuildSessionList()
    }

    func upsertWebhookSession(_ session: AgentSession) {
        let prev = webhookSessions[session.id]?.state
        webhookSessions[session.id] = session
        rebuildSessionList()

        if session.state == .waitingApproval && prev != .waitingApproval {
            notifySessionEvent(session: session, kind: .waitingApproval, duration: 10.0)
        } else if session.state == .completed && (prev == .running || prev == .waitingApproval) {
            notifySessionEvent(session: session, kind: .completed, duration: 10.0)
        }
    }

    func updateQuota(_ newQuota: QuotaSnapshot) {
        quota = newQuota
    }

    // MARK: - Approval Queue Management

    func enqueueApproval(
        _ approval: PendingApproval,
        onResolve: ((ApprovalDecision) -> Void)? = nil
    ) {
        pendingApprovals.removeAll { $0.id == approval.id }
        pendingApprovals.insert(approval, at: 0)
        selectedApprovalIndex = 0
        selectedSessionId = approval.sessionId
        if let onResolve {
            approvalResolvers[approval.id] = onResolve
        }

        if var session = webhookSessions[approval.sessionId] {
            session.state = .waitingApproval
            session.pendingHumanPrompt = approval.detail
            session.updatedAt = Date()
            webhookSessions[approval.sessionId] = session
            rebuildSessionList()
        }

        if soundEnabled {
            SoundService.shared.playApprovalRequested()
        }

        triggerAutoExpand(
            icon: "checkmark.shield.fill",
            message: "待你审批 · \(approval.title)",
            accentHex: 0xF59E0B,
            duration: 10.0
        )
    }

    func selectNextApproval(delta: Int) {
        guard pendingApprovals.count > 1 else { return }
        let count = pendingApprovals.count
        selectedApprovalIndex = (selectedApprovalIndex + delta + count) % count
    }

    func resolveActiveApproval(_ decision: ApprovalDecision) {
        guard let current = activeApproval else { return }
        resolveApproval(id: current.id, decision: decision)
    }

    func resolveApproval(id: String, decision: ApprovalDecision) {
        guard let idx = pendingApprovals.firstIndex(where: { $0.id == id }) else { return }
        let approval = pendingApprovals.remove(at: idx)
        selectedApprovalIndex = max(0, min(selectedApprovalIndex, pendingApprovals.count - 1))

        if let resolver = approvalResolvers.removeValue(forKey: id) {
            resolver(decision)
        }

        if var session = webhookSessions[approval.sessionId] {
            session.state = decision == .allow ? .running : .idle
            session.pendingHumanPrompt = nil
            session.updatedAt = Date()
            webhookSessions[approval.sessionId] = session
            rebuildSessionList()
        }

        if soundEnabled {
            if decision == .allow {
                SoundService.shared.playAllow()
            } else {
                SoundService.shared.playDeny()
            }
        }
        showToast(decision == .allow ? "已允许：\(approval.title)" : "已拒绝：\(approval.title)")
    }

    // MARK: - Window Jump, Toast & 10s Auto-Expand

    func jumpToSession(_ session: AgentSession) {
        let ok = WindowJumpService.shared.jump(
            appName: session.jumpTargetApp,
            windowHint: session.jumpWindowHint ?? session.title
        )
        if ok {
            showToast("已跳转至 \(session.jumpTargetApp)")
        } else {
            showToast("未找到运行中的 \(session.jumpTargetApp)")
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        lastToastMessage = message
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            lastToastMessage = nil
        }
    }

    func triggerAutoExpand(icon: String, message: String, accentHex: UInt32, duration: TimeInterval = 10.0) {
        guard autoPeekOnEvents else { return }
        peekClearTask?.cancel()
        activePeekEvent = PeekEvent(icon: icon, message: message, accentHex: accentHex)
        onRequestAutoExpand?(duration)

        peekClearTask = Task {
            try? await Task.sleep(nanoseconds: UInt64((duration + 0.5) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            activePeekEvent = nil
        }
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        let res = LaunchAtLoginService.shared.setEnabled(enabled)
        launchAtLogin = LaunchAtLoginService.shared.isEnabled
        showToast(res.message)
    }
}
