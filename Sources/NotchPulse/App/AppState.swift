import Foundation
import SwiftUI

private enum PrefKey {
    static let soundEnabled = "np.soundEnabled"
    static let soundVolume = "np.soundVolume"
    static let soundTheme = "np.soundTheme"
    static let showQuotaRemaining = "np.showQuotaRemaining"
    static let monitorAntigravity = "np.monitorAntigravity"
    static let monitorAgyQuota = "np.monitorAgyQuota"
    static let monitorClaudeLocal = "np.monitorClaudeLocal"
    static let monitorCodexLocal = "np.monitorCodexLocal"
    static let monitorDeepSeek = "np.monitorDeepSeek"
    static let monitorITerm2 = "np.monitorITerm2"
    static let autoPeekOnEvents = "np.autoPeekOnEvents"
    static let hoverExpandDelayMs = "np.hoverExpandDelayMs"
    static let hoverCollapseDelayMs = "np.hoverCollapseDelayMs"
    static let serverPort = "np.serverPort"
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
        didSet { defaults.set(soundEnabled, forKey: PrefKey.soundEnabled) }
    }
    @Published var soundVolume: Double {
        didSet {
            defaults.set(soundVolume, forKey: PrefKey.soundVolume)
            SoundService.shared.volume = Float(soundVolume)
        }
    }
    @Published var soundTheme: SoundTheme {
        didSet {
            defaults.set(soundTheme.rawValue, forKey: PrefKey.soundTheme)
            SoundService.shared.theme = soundTheme
        }
    }
    @Published var showQuotaRemaining: Bool {
        didSet { defaults.set(showQuotaRemaining, forKey: PrefKey.showQuotaRemaining) }
    }
    @Published var monitorAntigravity: Bool {
        didSet {
            defaults.set(monitorAntigravity, forKey: PrefKey.monitorAntigravity)
            if !monitorAntigravity {
                liveAntigravitySessions.removeAll()
                lastScan[.antigravity] = nil
                localQuota = nil
                refreshDisplayedQuota()
            }
            rebuildSessionList()
        }
    }
    @Published var monitorAgyQuota: Bool {
        didSet {
            defaults.set(monitorAgyQuota, forKey: PrefKey.monitorAgyQuota)
            if monitorAgyQuota {
                onRequestQuotaRefresh?()
            } else {
                officialQuota = nil
                refreshDisplayedQuota()
            }
        }
    }
    @Published var monitorClaudeLocal: Bool {
        didSet {
            defaults.set(monitorClaudeLocal, forKey: PrefKey.monitorClaudeLocal)
            if !monitorClaudeLocal {
                liveClaudeSessions.removeAll()
                lastScan[.claudeCode] = nil
            }
            rebuildSessionList()
        }
    }
    @Published var monitorCodexLocal: Bool {
        didSet {
            defaults.set(monitorCodexLocal, forKey: PrefKey.monitorCodexLocal)
            if !monitorCodexLocal {
                liveCodexSessions.removeAll()
                lastScan[.codex] = nil
            }
            rebuildSessionList()
        }
    }
    @Published var monitorDeepSeek: Bool {
        didSet {
            defaults.set(monitorDeepSeek, forKey: PrefKey.monitorDeepSeek)
            if !monitorDeepSeek {
                liveDeepSeekSessions.removeAll()
                lastScan[.deepseekHarness] = nil
            }
            rebuildSessionList()
        }
    }
    @Published var monitorITerm2: Bool {
        didSet {
            defaults.set(monitorITerm2, forKey: PrefKey.monitorITerm2)
            if !monitorITerm2 {
                liveITermSessions.removeAll()
            }
            rebuildSessionList()
        }
    }
    @Published var autoPeekOnEvents: Bool {
        didSet { defaults.set(autoPeekOnEvents, forKey: PrefKey.autoPeekOnEvents) }
    }
    @Published var hoverExpandDelayMs: Double {
        didSet { defaults.set(hoverExpandDelayMs, forKey: PrefKey.hoverExpandDelayMs) }
    }
    @Published var hoverCollapseDelayMs: Double {
        didSet { defaults.set(hoverCollapseDelayMs, forKey: PrefKey.hoverCollapseDelayMs) }
    }
    @Published var serverPort: UInt16 {
        didSet { defaults.set(Int(serverPort), forKey: PrefKey.serverPort) }
    }
    @Published var launchAtLogin: Bool = false

    // Physical notch geometry detected from NSScreen
    @Published var hardwareNotchWidth: CGFloat = 188
    @Published var hardwareNotchHeight: CGFloat = 32
    @Published var hasHardwareNotch: Bool = true

    // Live runtime state (default selectedSessionId = "" so rows start compact)
    @Published var sessions: [AgentSession] = []
    @Published var selectedSessionId: String? = ""
    @Published private(set) var pendingApprovals: [PendingApproval] = []
    @Published private(set) var selectedApprovalIndex: Int = 0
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

    private struct Signal {
        let state: SessionActivityState
        let token: String?
        let done: Int
        let observedAt: Date
    }
    private var lastScan: [AgentSource: [String: Signal]] = [:]
    private var localQuota: QuotaSnapshot?
    private var officialQuota: QuotaSnapshot?
    private var customQuota: QuotaSnapshot?
    private let defaults: UserDefaults

    private var toastTask: Task<Void, Never>?
    private var peekClearTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            PrefKey.soundEnabled: true,
            PrefKey.soundVolume: 0.82,
            PrefKey.soundTheme: SoundTheme.retroArcade.rawValue,
            PrefKey.showQuotaRemaining: true,
            PrefKey.monitorAntigravity: true,
            PrefKey.monitorAgyQuota: true,
            PrefKey.monitorClaudeLocal: true,
            PrefKey.monitorCodexLocal: true,
            PrefKey.monitorDeepSeek: true,
            PrefKey.monitorITerm2: true,
            PrefKey.autoPeekOnEvents: true,
            PrefKey.hoverExpandDelayMs: 65.0,
            PrefKey.hoverCollapseDelayMs: 220.0,
            PrefKey.serverPort: 17890
        ])

        self.soundEnabled = defaults.bool(forKey: PrefKey.soundEnabled)
        let savedVol = defaults.double(forKey: PrefKey.soundVolume)
        let initialVol = min(1, max(0, savedVol))
        self.soundVolume = initialVol
        SoundService.shared.volume = Float(initialVol)

        let savedThemeRaw = defaults.string(forKey: PrefKey.soundTheme) ?? SoundTheme.retroArcade.rawValue
        let initialTheme = SoundTheme(rawValue: savedThemeRaw) ?? .retroArcade
        self.soundTheme = initialTheme
        SoundService.shared.theme = initialTheme
        self.showQuotaRemaining = defaults.bool(forKey: PrefKey.showQuotaRemaining)

        self.monitorAgyQuota = defaults.bool(forKey: PrefKey.monitorAgyQuota)
        self.monitorAntigravity = defaults.bool(forKey: PrefKey.monitorAntigravity)
        self.monitorClaudeLocal = defaults.bool(forKey: PrefKey.monitorClaudeLocal)
        self.monitorCodexLocal = defaults.bool(forKey: PrefKey.monitorCodexLocal)
        self.monitorDeepSeek = defaults.bool(forKey: PrefKey.monitorDeepSeek)
        self.monitorITerm2 = defaults.bool(forKey: PrefKey.monitorITerm2)
        self.autoPeekOnEvents = defaults.bool(forKey: PrefKey.autoPeekOnEvents)
        self.hoverExpandDelayMs = defaults.double(forKey: PrefKey.hoverExpandDelayMs)
        self.hoverCollapseDelayMs = defaults.double(forKey: PrefKey.hoverCollapseDelayMs)
        let savedPort = defaults.integer(forKey: PrefKey.serverPort)
        self.serverPort = (1025...65535).contains(savedPort) ? UInt16(savedPort) : 17890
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

    private func hasClaudeHook(_ session: AgentSession) -> Bool {
        guard session.id.hasPrefix("cc-local-") else { return false }
        let raw = String(session.id.dropFirst("cc-local-".count))
        return webhookSessions["claude-" + raw] != nil
    }

    func rebuildSessionList() {
        var combined: [AgentSession] = []
        combined.append(contentsOf: webhookSessions.values)
        if monitorAntigravity {
            combined.append(contentsOf: liveAntigravitySessions)
        }
        if monitorClaudeLocal {
            combined.append(contentsOf: liveClaudeSessions.filter { !hasClaudeHook($0) })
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

        combined.sort { $0.precedes($1) }
        if combined != sessions { sessions = combined }
        if let sel = selectedSessionId, !sel.isEmpty, !sessions.contains(where: { $0.id == sel }) {
            selectedSessionId = ""
        }
    }

    // MARK: - Source Updates & Automatic 10s Event Notification

    private func processTransitions(sourceKey: AgentSource, updated: [AgentSession]) {
        // Keep recent signals across transient empty scans or changes in the ranked slice.
        // Disabling a source drops its history so the first scan after re-enabling is silent.
        let now = Date()
        let previous = lastScan[sourceKey]?.filter { now.timeIntervalSince($0.value.observedAt) < 120 }
        var current = previous ?? [:]
        var target: AgentSession?
        var stepDone = false
        for session in updated {
            let signal = Signal(state: session.state, token: session.eventToken, done: session.doneCount, observedAt: now)
            current[session.id] = signal
            guard let previous else { continue }
            let prior = previous[session.id]
            let age = now.timeIntervalSince(session.updatedAt)
            // A disappearing prompt or an old thread entering the visible slice isn't a new event.
            guard age >= -5, age < (prior == nil ? 20 : 120) else { continue }
            let newToken = signal.token != nil && signal.token != prior?.token
            switch signal.state {
            case .waitingApproval where prior?.state != .waitingApproval || newToken:
                break
            case .completed where prior == nil || prior?.state == .running ||
                    prior?.state == .waitingApproval || (newToken && prior?.token != nil):
                break
            case .running:
                if let prior, signal.done > prior.done { stepDone = true }
                continue
            default:
                continue
            }
            if let target {
                if target.state.displayPriority > signal.state.displayPriority { continue }
                if target.state == signal.state && target.updatedAt >= session.updatedAt { continue }
            }
            target = session
        }
        lastScan[sourceKey] = current
        if let target {
            notifySessionEvent(session: target, kind: target.state)
        } else if stepDone && soundEnabled {
            SoundService.shared.playStepDone()
        }
    }

    func notifySessionEvent(session: AgentSession, kind: SessionActivityState, duration: TimeInterval = 10.0) {
        let preserveQuestion = kind == .completed && activeSession?.state == .waitingApproval
        if activeApproval == nil && autoPeekOnEvents && !preserveQuestion {
            selectedSessionId = session.id
            expandAllTasks = false
        }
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
            if monitorAgyQuota && session.source == .antigravity {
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
        guard monitorAntigravity else { return }
        liveAntigravitySessions = newSessions
        // lastUpdated advances every poll even if both displayed windows are unchanged.
        if localQuota?.shortWindow != computedQuota?.shortWindow || localQuota?.longWindow != computedQuota?.longWindow {
            localQuota = computedQuota
            refreshDisplayedQuota()
        }
        rebuildSessionList()
        processTransitions(sourceKey: .antigravity, updated: newSessions)
    }

    func updateClaudeLocalSessions(_ newSessions: [AgentSession]) {
        guard monitorClaudeLocal else { return }
        liveClaudeSessions = newSessions
        rebuildSessionList()
        processTransitions(sourceKey: .claudeCode, updated: newSessions.filter { !hasClaudeHook($0) })
    }

    func updateCodexLocalSessions(_ newSessions: [AgentSession]) {
        guard monitorCodexLocal else { return }
        liveCodexSessions = newSessions
        rebuildSessionList()
        processTransitions(sourceKey: .codex, updated: newSessions)
    }

    func updateDeepSeekSessions(_ newSessions: [AgentSession]) {
        guard monitorDeepSeek else { return }
        liveDeepSeekSessions = newSessions
        rebuildSessionList()
        processTransitions(sourceKey: .deepseekHarness, updated: newSessions)
    }

    func updateITermSessions(_ newSessions: [AgentSession]) {
        guard monitorITerm2 else { return }
        liveITermSessions = newSessions
        rebuildSessionList()
    }

    func upsertWebhookSession(_ value: AgentSession, notify: Bool = true) {
        var session = value
        let previous = webhookSessions[session.id]
        session.startedAt = previous?.startedAt ?? session.startedAt
        switch session.state {
        case .completed, .error, .idle:
            session.hookQuestions.removeAll()
            session.pendingHumanPrompt = nil
            for approval in pendingApprovals where approval.sessionId == session.id {
                removeApproval(id: approval.id, decision: .deny)
            }
        case .running, .waitingApproval:
            let pending = activeApproval?.sessionId == session.id ? activeApproval :
                pendingApprovals.first(where: { $0.sessionId == session.id })
            if let pending {
                session.state = .waitingApproval
                session.pendingHumanPrompt = pending.detail
                session.currentAction = pending.title
            } else {
                session.restoreHookQuestion()
            }
        }
        webhookSessions[session.id] = session
        // Avoid unbounded growth in a long-lived menu-bar process. Never evict pending decisions.
        if webhookSessions.count > 100 {
            let pinned = Set(pendingApprovals.map(\.sessionId))
            let oldest = webhookSessions.values.filter { $0.id != session.id && !pinned.contains($0.id) }
                .min { $0.updatedAt < $1.updatedAt }
            if let oldest { webhookSessions[oldest.id] = nil }
        }
        rebuildSessionList()
        guard notify else { return }
        if session.state == .waitingApproval && previous?.state != .waitingApproval {
            notifySessionEvent(session: session, kind: .waitingApproval)
        } else if session.state == .completed && (previous?.state == .running || previous?.state == .waitingApproval) {
            notifySessionEvent(session: session, kind: .completed)
        }
    }

    func updateQuota(_ newQuota: QuotaSnapshot) {
        customQuota = newQuota
        refreshDisplayedQuota()
    }

    func updateAgyQuota(_ snapshot: QuotaSnapshot?) {
        guard monitorAgyQuota else { return }
        officialQuota = snapshot
        // An explicit push lasts until the next successful official refresh.
        if snapshot != nil { customQuota = nil }
        refreshDisplayedQuota()
    }

    private func refreshDisplayedQuota() {
        let next = customQuota ?? officialQuota ?? localQuota ?? .initial
        if quota != next { quota = next }
    }

    // MARK: - Approval Queue Management

    @discardableResult
    func enqueueApproval(
        _ approval: PendingApproval,
        onResolve: ((ApprovalDecision) -> Void)? = nil
    ) -> Bool {
        guard !pendingApprovals.contains(where: { $0.id == approval.id }) else { return false }
        pendingApprovals.append(approval)
        if pendingApprovals.count == 1 {
            selectedApprovalIndex = 0
            selectedSessionId = approval.sessionId
        }
        approvalResolvers[approval.id] = onResolve
        updateApprovalSession(approval.sessionId)
        if soundEnabled { SoundService.shared.playApprovalRequested() }
        triggerAutoExpand(
            icon: "checkmark.shield.fill",
            message: "待你审批 · \(approval.title)",
            accentHex: 0xF59E0B,
            duration: 10.0
        )
        return true
    }

    func selectNextApproval(delta: Int) {
        guard pendingApprovals.count > 1 else { return }
        let count = pendingApprovals.count
        selectedApprovalIndex = (selectedApprovalIndex + delta + count) % count
        selectedSessionId = activeApproval?.sessionId
        if let id = activeApproval?.sessionId { updateApprovalSession(id) }
    }

    func resolveActiveApproval(_ decision: ApprovalDecision) {
        guard let current = activeApproval else { return }
        resolveApproval(id: current.id, decision: decision)
    }

    private func removeApproval(id: String, decision: ApprovalDecision) {
        guard let idx = pendingApprovals.firstIndex(where: { $0.id == id }) else { return }
        pendingApprovals.remove(at: idx)
        if idx < selectedApprovalIndex { selectedApprovalIndex -= 1 }
        selectedApprovalIndex = max(0, min(selectedApprovalIndex, pendingApprovals.count - 1))
        if let next = activeApproval { selectedSessionId = next.sessionId }
        let resolver = approvalResolvers.removeValue(forKey: id)
        resolver?(decision)
    }

    private func updateApprovalSession(_ id: String, decision: ApprovalDecision? = nil) {
        guard var session = webhookSessions[id] else { return }
        let pending = activeApproval?.sessionId == id ? activeApproval :
            pendingApprovals.first(where: { $0.sessionId == id })
        session.pendingHumanPrompt = pending?.detail
        if let pending {
            session.state = .waitingApproval
            session.currentAction = pending.title
        } else if let decision {
            session.state = decision == .allow ? .running : .idle
            session.currentAction = decision == .allow ? "已允许，等待执行结果" : "已拒绝"
            session.restoreHookQuestion()
        }
        session.updatedAt = Date()
        webhookSessions[id] = session
        rebuildSessionList()
    }

    func resolveApproval(id: String, decision: ApprovalDecision, silent: Bool = false) {
        guard let approval = pendingApprovals.first(where: { $0.id == id }) else { return }
        // PermissionRequest has no call ID. Only clear a denied question if it is unambiguous.
        if decision == .deny, let tool = approval.toolName, var session = webhookSessions[approval.sessionId],
           session.hookQuestions.filter({ $0.tool == tool }).count == 1 {
            session.hookQuestions.removeAll { $0.tool == tool }
            webhookSessions[session.id] = session
        }
        removeApproval(id: id, decision: decision)
        updateApprovalSession(approval.sessionId, decision: decision)
        guard !silent else { return }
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
