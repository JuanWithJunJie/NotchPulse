import Foundation
import SwiftUI

private enum PrefKey {
    static let softAgents = "np.softAgents"
    static let companion = "np.companion"
    static let soundEnabled = "np.soundEnabled"
    static let alertsOnly = "np.alertsOnly"
    static let soundVolume = "np.soundVolume"
    static let soundTheme = "np.soundTheme"
    static let showQuotaRemaining = "np.showQuotaRemaining"
    static let selectedQuotaProvider = "np.selectedQuotaProvider"
    static let syncCodexQuota = "np.syncCodexQuota"
    static let syncClaudeQuota = "np.syncClaudeQuota"
    static let syncDeepSeekQuota = "np.syncDeepSeekQuota"
    static let inferReplyQuestions = "np.inferReplyQuestions"
    static let sortSessionsByRecency = "np.sortSessionsByRecency"
    static let showInactiveSessions = "np.showInactiveSessions"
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
    @Published var isExpanded = false {
        didSet {
            if !isExpanded { isHoveringQuotaCarousel = false }
            scheduleQuotaCarousel()
        }
    }
    @Published var isPinned: Bool = false
    @Published var showSettings: Bool = false
    @Published var showUsageDetail: Bool = false
    @Published var isRefreshingQuota: Bool = false
    @Published var expandAllTasks: Bool = false

    // Only publish the start and cancellation. The hairline owns intermediate frames.
    @Published var autoCollapseInterval: DateInterval?

    // Persisted Preferences
    @Published var softAgents: Bool {
        didSet { defaults.set(softAgents, forKey: PrefKey.softAgents) }
    }
    @Published var companion: Companion {
        didSet {
            defaults.set(companion.rawValue, forKey: PrefKey.companion)
            SoundService.shared.companion = companion
        }
    }
    @Published var soundEnabled: Bool {
        didSet {
            defaults.set(soundEnabled, forKey: PrefKey.soundEnabled)
            SoundService.shared.enabled = soundEnabled
        }
    }
    @Published var alertsOnly: Bool {
        didSet {
            defaults.set(alertsOnly, forKey: PrefKey.alertsOnly)
            SoundService.shared.alertsOnly = alertsOnly
        }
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
    @Published var inferReplyQuestions: Bool {
        didSet {
            defaults.set(inferReplyQuestions, forKey: PrefKey.inferReplyQuestions)
            lastScan.removeAll()
        }
    }
    @Published var sortSessionsByRecency: Bool {
        didSet {
            defaults.set(sortSessionsByRecency, forKey: PrefKey.sortSessionsByRecency)
            rebuildSessionList()
        }
    }
    @Published var showInactiveSessions: Bool {
        didSet {
            defaults.set(showInactiveSessions, forKey: PrefKey.showInactiveSessions)
            rebuildSessionList()
        }
    }
    @Published var selectedQuotaProvider: AgentSource {
        didSet {
            defaults.set(selectedQuotaProvider.rawValue, forKey: PrefKey.selectedQuotaProvider)
            pushedProvider = nil
            refreshDisplayedQuota()
            quotaCarouselIndex = carouselQuotaProviders.firstIndex(of: selectedQuotaProvider) ?? 0
        }
    }
    @Published var syncCodexQuota: Bool {
        didSet { quotaSettingChanged(.codex, syncCodexQuota, key: PrefKey.syncCodexQuota) }
    }
    @Published var syncClaudeQuota: Bool {
        didSet { quotaSettingChanged(.claudeCode, syncClaudeQuota, key: PrefKey.syncClaudeQuota) }
    }
    @Published var syncDeepSeekQuota: Bool {
        didSet { quotaSettingChanged(.deepseekHarness, syncDeepSeekQuota, key: PrefKey.syncDeepSeekQuota) }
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
        didSet { quotaSettingChanged(.antigravity, monitorAgyQuota, key: PrefKey.monitorAgyQuota) }
    }
    @Published var monitorClaudeLocal: Bool {
        didSet {
            quotaSettingChanged(.claudeCode, monitorClaudeLocal, key: PrefKey.monitorClaudeLocal)
            if !monitorClaudeLocal {
                liveClaudeSessions.removeAll()
                lastScan[.claudeCode] = nil
            }
            rebuildSessionList()
        }
    }
    @Published var monitorCodexLocal: Bool {
        didSet {
            quotaSettingChanged(.codex, monitorCodexLocal, key: PrefKey.monitorCodexLocal)
            if !monitorCodexLocal {
                liveCodexSessions.removeAll()
                lastScan[.codex] = nil
            }
            rebuildSessionList()
        }
    }
    @Published var monitorDeepSeek: Bool {
        didSet {
            quotaSettingChanged(.deepseekHarness, monitorDeepSeek, key: PrefKey.monitorDeepSeek)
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
    static let quotaProviders: [AgentSource] = [.antigravity, .codex, .claudeCode, .deepseekHarness]
    @Published private(set) var quota: QuotaSnapshot = .initial
    @Published private(set) var quotasByProvider: [AgentSource: QuotaSnapshot] = [:]
    @Published private(set) var quotaCarouselIndex = 0
    var isHoveringQuotaCarousel = false
    private var carouselTask: Task<Void, Never>?
    @Published var serverRunning: Bool = false
    @Published var lastToastMessage: String?
    @Published var activePeekEvent: PeekEvent?
    @Published var recentlyCompletedUntil: Date? = nil
    @Published private(set) var lastReaction: PixelReaction?
    @Published private var recentFailure: PixelReaction?

    var islandActivity: SessionActivityState {
        if waitingHumanCount > 0 { return .waitingApproval }
        if sessions.contains(where: { $0.state == .running }) { return .running }
        if let id = recentFailure?.sessionID, sessions.contains(where: { $0.id == id && $0.state == .error }) {
            return .error
        }
        return hasRecentlyCompleted ? .completed : .idle
    }

    /// Keep the collapsed companion and its progress counter on the same session.
    var islandSession: AgentSession? {
        let activity = islandActivity
        if activity == .waitingApproval, let pending = activeApproval,
           let session = sessions.first(where: { $0.id == pending.sessionId }) { return session }
        let event = activity == .error ? recentFailure : lastReaction
        if event?.cue.activity == activity,
           let match = sessions.first(where: { $0.id == event?.sessionID && $0.state == activity }) {
            return match
        }
        return sessions.first { $0.state == activity } ?? activeSession ?? sessions.first
    }

    func play(_ cue: PixelCue, source: AgentSource, preview: Bool = false) {
        guard soundEnabled else { return }
        SoundService.shared.play(cue, preview: preview, agent: softAgents ? source : nil)
    }

    // A new failure gets a short reaction without opening the drawer or changing selection.
    // A stale scan, a repeated error or a simultaneous approval must not trigger it.
    private func showFailure(_ session: AgentSession) {
        guard waitingHumanCount == 0, session.updatedAt >= visibilityCutoff(at: Date()) else { return }
        let failure = PixelReaction(.failure, sessionID: session.id)
        recentFailure = failure
        lastReaction = failure
        play(.failure, source: session.source)
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            if self?.recentFailure == failure { self?.recentFailure = nil }
        }
    }

    private func signal(_ cue: PixelCue, sessionID: String, source: AgentSource) {
        // A simultaneous completion must not cut a visible request's wave short.
        if cue == .taskCompleted, waitingHumanCount > 0, reaction(for: .waitingApproval) != nil { return }
        lastReaction = PixelReaction(cue, sessionID: sessionID)
        play(cue, source: source)
    }

    func reaction(for activity: SessionActivityState, sessionID: String? = nil) -> PixelReaction? {
        guard let reaction = lastReaction, reaction.cue.activity == activity,
              sessionID == nil || reaction.sessionID == sessionID,
              reaction.phase(at: .now, reduced: false) != .rest else { return nil }
        return reaction
    }
    var lastTransitionLog: String = "none"

    // Callback hooked by NotchWindowController to trigger 10s auto-expand & refold
    var onRequestAutoExpand: ((TimeInterval) -> Void)?
    var onRequestCollapse: (() -> Void)?
    var onQuotaAccessChanged: ((AgentSource) -> Void)?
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
    private var subscriptions: [AgentSource: QuotaSnapshot] = [:]
    private var customQuotas: [AgentSource: QuotaSnapshot] = [:]
    private var pushedProvider: AgentSource?
    private var observedLiveHooks: Set<String> = []
    private var closedClaudeSessions: [String: Date] = [:]
    private let defaults: UserDefaults

    private var toastTask: Task<Void, Never>?
    private var peekClearTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            PrefKey.softAgents: true,
            PrefKey.soundEnabled: true,
            PrefKey.alertsOnly: false,
            PrefKey.soundVolume: 0.82,
            PrefKey.soundTheme: SoundTheme.crystal.rawValue,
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

        let savedCompanion = defaults.string(forKey: PrefKey.companion).flatMap(Companion.init(rawValue:))
        let initialCompanion = savedCompanion ?? .onigiri
        self.softAgents = defaults.bool(forKey: PrefKey.softAgents)
        self.companion = initialCompanion
        SoundService.shared.companion = initialCompanion
        self.soundEnabled = defaults.bool(forKey: PrefKey.soundEnabled)
        self.alertsOnly = defaults.bool(forKey: PrefKey.alertsOnly)
        let savedVol = defaults.double(forKey: PrefKey.soundVolume)
        let initialVol = min(1, max(0, savedVol))
        self.soundVolume = initialVol
        SoundService.shared.volume = Float(initialVol)

        let savedThemeRaw = defaults.string(forKey: PrefKey.soundTheme) ?? SoundTheme.crystal.rawValue
        let initialTheme = SoundTheme(rawValue: savedThemeRaw) ?? .crystal
        self.soundTheme = initialTheme
        SoundService.shared.theme = initialTheme
        self.showQuotaRemaining = defaults.bool(forKey: PrefKey.showQuotaRemaining)

        let savedProvider = AgentSource(rawValue: defaults.string(forKey: PrefKey.selectedQuotaProvider) ?? "")
        self.selectedQuotaProvider = savedProvider.flatMap { Self.quotaProviders.contains($0) ? $0 : nil } ?? .antigravity
        self.inferReplyQuestions = defaults.bool(forKey: PrefKey.inferReplyQuestions)
        self.sortSessionsByRecency = defaults.bool(forKey: PrefKey.sortSessionsByRecency)
        self.showInactiveSessions = defaults.bool(forKey: PrefKey.showInactiveSessions)
        self.syncClaudeQuota = defaults.bool(forKey: PrefKey.syncClaudeQuota)
        self.syncCodexQuota = defaults.bool(forKey: PrefKey.syncCodexQuota)
        self.syncDeepSeekQuota = defaults.bool(forKey: PrefKey.syncDeepSeekQuota)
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
        SoundService.shared.enabled = soundEnabled
        SoundService.shared.alertsOnly = alertsOnly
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

    private func visibilityCutoff(at now: Date) -> Date {
        showInactiveSessions ? .distantPast : AgentSession.activityCutoff(at: now)
    }

    private func isVisibleHook(_ hook: AgentSession, since cutoff: Date) -> Bool {
        hook.updatedAt >= cutoff || pendingApprovals.contains { $0.sessionId == hook.id }
    }

    private func hasClaudeHook(_ session: AgentSession, since cutoff: Date) -> Bool {
        guard session.id.hasPrefix("cc-local-") else { return false }
        let raw = String(session.id.dropFirst("cc-local-".count))
        if let closedAt = closedClaudeSessions[raw], session.updatedAt <= closedAt { return true }
        guard let hook = webhookSessions["claude-" + raw] else { return false }
        return isVisibleHook(hook, since: cutoff)
    }

    func rebuildSessionList(now: Date = Date()) {
        let cutoff = visibilityCutoff(at: now)
        var combined: [AgentSession] = []
        for var session in webhookSessions.values {
            // Hide stale rows without dropping hook state or resolving real approval callbacks.
            guard isVisibleHook(session, since: cutoff) else { continue }
            // Hooks own live state, but the matching local log may know the exact desktop or terminal.
            if monitorClaudeLocal, session.id.hasPrefix("claude-") {
                let localID = "cc-local-" + session.id.dropFirst("claude-".count)
                if let local = liveClaudeSessions.first(where: { $0.id == localID }) {
                    session.jumpTargetApp = local.jumpTargetApp
                    session.jumpWindowHint = local.jumpWindowHint ?? session.jumpWindowHint
                    session.nativeSessionId = local.nativeSessionId
                    session.deepLinkURL = local.deepLinkURL
                    session.jumpTTY = local.jumpTTY
                }
            }
            combined.append(session)
        }
        if monitorAntigravity {
            combined.append(contentsOf: liveAntigravitySessions.filter { $0.updatedAt >= cutoff })
        }
        if monitorClaudeLocal {
            combined.append(contentsOf: liveClaudeSessions.filter { $0.updatedAt >= cutoff && !hasClaudeHook($0, since: cutoff) })
        }
        if monitorCodexLocal {
            combined.append(contentsOf: liveCodexSessions.filter { $0.updatedAt >= cutoff })
        }
        if monitorDeepSeek {
            combined.append(contentsOf: liveDeepSeekSessions.filter { $0.updatedAt >= cutoff })
        }
        if monitorITerm2 {
            combined.append(contentsOf: liveITermSessions.lazy.filter { $0.updatedAt >= cutoff }.prefix(4))
        }

        if sortSessionsByRecency {
            combined.sort { $0.updatedAt == $1.updatedAt ? $0.id < $1.id : $0.updatedAt > $1.updatedAt }
        } else {
            combined.sort { $0.precedes($1) }
        }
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
        var failure: AgentSession?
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
            case .error where prior?.state == .running || prior?.state == .waitingApproval:
                if session.updatedAt > (failure?.updatedAt ?? .distantPast) { failure = session }
                continue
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
        } else if let failure {
            showFailure(failure)
        } else if stepDone && soundEnabled {
            play(.stepDone, source: sourceKey)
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
            signal(.approval, sessionID: session.id, source: session.source)
            let hint = session.pendingHumanPrompt ?? "需要你的确认或回复"
            triggerAutoExpand(
                icon: "exclamationmark.bubble.fill",
                message: "待你处理 · \(session.title)（\(hint)）",
                accentHex: 0xF59E0B,
                duration: duration
            )
        } else if kind == .completed {
            // The short celebration settles to a green resting pose for the rest of the 25s.
            recentlyCompletedUntil = Date().addingTimeInterval(25.0)
            DispatchQueue.main.asyncAfter(deadline: .now() + 25.5) { [weak self] in
                guard let self else { return }
                if let until = self.recentlyCompletedUntil, until <= Date() {
                    self.recentlyCompletedUntil = nil
                }
            }
            signal(.taskCompleted, sessionID: session.id, source: session.source)
            if Self.quotaProviders.contains(session.source) {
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
        let now = Date()
        rebuildSessionList(now: now)
        let cutoff = visibilityCutoff(at: now)
        processTransitions(sourceKey: .claudeCode, updated: newSessions.filter { !hasClaudeHook($0, since: cutoff) })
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

    func webhookSession(id: String) -> AgentSession? { webhookSessions[id] }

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
            if let oldest {
                webhookSessions[oldest.id] = nil
                observedLiveHooks.remove(oldest.id)
            }
        }
        rebuildSessionList()
        guard notify, isVisibleHook(session, since: visibilityCutoff(at: Date())) else { return }
        if session.state == .waitingApproval && previous?.state != .waitingApproval {
            notifySessionEvent(session: session, kind: .waitingApproval)
        } else if session.state == .completed && (previous?.state == .running || previous?.state == .waitingApproval) {
            notifySessionEvent(session: session, kind: .completed)
        } else if session.state == .error && (previous?.state == .running || previous?.state == .waitingApproval) {
            showFailure(session)
        }
    }

    func removeWebhookSession(id: String, now: Date = Date()) {
        webhookSessions[id] = nil
        observedLiveHooks.remove(id)
        if id.hasPrefix("claude-") {
            let raw = String(id.dropFirst("claude-".count))
            closedClaudeSessions[raw] = now
            // Prevent an old local log from resurrecting a closed hook in the next poll.
            if closedClaudeSessions.count > 100, let oldest = closedClaudeSessions.min(by: { $0.value < $1.value }) {
                closedClaudeSessions[oldest.key] = nil
            }
        }
        for approval in pendingApprovals where approval.sessionId == id {
            removeApproval(id: approval.id, decision: .deny)
        }
        rebuildSessionList()
    }

    func pruneDeadWebhookSessions(liveness: AgentLivenessSnapshot, now: Date) {
        // The inventory tick also runs when all file monitors are off.
        let cutoff = visibilityCutoff(at: now)
        if sessions.contains(where: { $0.updatedAt < cutoff }) {
            rebuildSessionList(now: now)
        }
        let pending = Set(pendingApprovals.map(\.sessionId))
        for (id, session) in webhookSessions {
            guard liveness.inspectedSources.contains(session.source) else { continue }
            let alive: Bool
            switch session.source {
            case .claudeCode:
                guard monitorClaudeLocal else { continue }
                let raw = id.hasPrefix("claude-") ? String(id.dropFirst("claude-".count)) : id
                if liveness.liveClaudeCliSessionIds.contains(raw) {
                    observedLiveHooks.insert(id)
                    continue
                }
                guard liveness.isClaudeRegistryComplete else { continue }
                alive = liveness.isClaudeDesktopRunning ||
                    (liveness.hasRunningClaudeCLI && !observedLiveHooks.contains(id))
            case .codex:
                guard monitorCodexLocal else { continue }
                alive = liveness.hasRunningCodexTUI || liveness.hasRunningCodexExec ||
                    liveness.isCodexDesktopRunning || liveness.isVSCodeOrCursorRunning ||
                    liveness.isChatGPTRunning || liveness.lockedCodexThreadIds.contains(id)
                if liveness.lockedCodexThreadIds.contains(id) { observedLiveHooks.insert(id) }
            default: continue
            }
            // Generic webhooks may represent a remote client with no local process.
            guard !alive, id.hasPrefix("claude-") || observedLiveHooks.contains(id),
                  !pending.contains(id), now.timeIntervalSince(session.updatedAt) > 15 else { continue }
            removeWebhookSession(id: id, now: now)
        }
    }

    // MARK: - Provider-specific subscription, local and explicit push data

    func quotaAccess(for provider: AgentSource) -> QuotaAccess {
        switch provider {
        case .antigravity: return QuotaAccess(remote: monitorAgyQuota, local: false)
        case .codex: return QuotaAccess(remote: syncCodexQuota, local: monitorCodexLocal)
        case .claudeCode: return QuotaAccess(remote: syncClaudeQuota, local: monitorClaudeLocal)
        case .deepseekHarness: return QuotaAccess(remote: syncDeepSeekQuota, local: monitorDeepSeek)
        default: return QuotaAccess(remote: false, local: false)
        }
    }

    private func quotaSettingChanged(_ provider: AgentSource, _ value: Bool, key: String) {
        defaults.set(value, forKey: key)
        subscriptions[provider] = nil
        refreshDisplayedQuota()
        onQuotaAccessChanged?(provider)
    }

    func updateQuota(_ newQuota: QuotaSnapshot) {
        customQuotas[newQuota.provider] = newQuota
        pushedProvider = newQuota.provider
        refreshDisplayedQuota()
    }

    func updateAgyQuota(_ snapshot: QuotaSnapshot?) {
        guard monitorAgyQuota else { return }
        updateSubscription(.antigravity, snapshot: snapshot)
    }

    func updateSubscription(_ provider: AgentSource, snapshot: QuotaSnapshot?) {
        let access = quotaAccess(for: provider)
        if let snapshot {
            guard snapshot.provider == provider, snapshot.isOfficial ? access.remote : access.local || access.remote else { return }
            if snapshot.isOfficial {
                customQuotas[provider] = nil
                if pushedProvider == provider { pushedProvider = nil }
            }
        }
        subscriptions[provider] = snapshot
        refreshDisplayedQuota()
    }

    private func refreshDisplayedQuota() {
        var all = subscriptions
        if all[.antigravity] == nil { all[.antigravity] = localQuota }
        all.merge(customQuotas) { _, pushed in pushed }
        if all != quotasByProvider {
            let previous = carouselQuotaProviders
            let current = currentCarouselQuotaProvider
            quotasByProvider = all
            if previous != carouselQuotaProviders {
                let preferred = previous.contains(selectedQuotaProvider) ? current : selectedQuotaProvider
                quotaCarouselIndex = carouselQuotaProviders.firstIndex(of: preferred)
                    ?? carouselQuotaProviders.firstIndex(of: current) ?? 0
                scheduleQuotaCarousel()
            }
        }
        let firstAvailable = availableQuotaProviders.compactMap { all[$0] }.first { $0.hasReadout }
        let selected = all[selectedQuotaProvider].flatMap { $0.hasReadout ? $0 : nil }
        let next = pushedProvider.flatMap { all[$0] } ?? selected ?? firstAvailable ?? all[selectedQuotaProvider] ?? .initial
        if quota != next { quota = next }
    }

    var availableQuotaProviders: [AgentSource] {
        Self.quotaProviders + [.webhook, .iTerm2].filter { quotasByProvider[$0] != nil }
    }

    func quotaSnapshot(for provider: AgentSource) -> QuotaSnapshot {
        if let snapshot = quotasByProvider[provider] { return snapshot }
        var empty = QuotaSnapshot.placeholder(for: provider)
        let access = quotaAccess(for: provider)
        if !access.local && !access.remote {
            empty.statusNote = "额度同步已关闭，可在设置中开启"
        } else if !isRefreshingQuota {
            empty.statusNote = "暂无可用额度数据"
        }
        return empty
    }

    var carouselQuotaProviders: [AgentSource] {
        Self.quotaProviders.filter { quotasByProvider[$0]?.isOfficial == true }
    }

    var currentCarouselQuotaProvider: AgentSource {
        if showUsageDetail { return selectedQuotaProvider }
        if let pushedProvider { return pushedProvider }
        let eligible = carouselQuotaProviders
        guard !eligible.isEmpty else { return quota.provider }
        return eligible[quotaCarouselIndex % eligible.count]
    }

    private func scheduleQuotaCarousel() {
        carouselTask?.cancel()
        carouselTask = nil
        guard isExpanded, carouselQuotaProviders.count > 1 else { return }
        carouselTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 3_500_000_000) } catch { return }
                guard let self else { return }
                self.advanceQuotaCarousel()
            }
        }
    }

    func advanceQuotaCarousel() {
        let count = carouselQuotaProviders.count
        guard isExpanded, !showUsageDetail, !showSettings, !isHoveringQuotaCarousel,
              pushedProvider == nil, count > 1 else { return }
        quotaCarouselIndex = (quotaCarouselIndex + 1) % count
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
        signal(.approval, sessionID: approval.sessionId,
               source: sessions.first { $0.id == approval.sessionId }?.source ?? .webhook)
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
        play(decision == .allow ? .allow : .deny,
             source: sessions.first { $0.id == approval.sessionId }?.source ?? .webhook)
        showToast(decision == .allow ? "已允许：\(approval.title)" : "已拒绝：\(approval.title)")
    }

    // MARK: - Window Jump, Toast & 10s Auto-Expand

    func jumpToSession(_ session: AgentSession) {
        let visibleApproval = activeApproval
        WindowJumpService.shared.jump(to: session) { [weak self] result in
            guard let self else { return }
            self.showToast(result.message)
            guard self.activeApproval == visibleApproval, !self.showSettings, !self.showUsageDetail else { return }
            if result.focusedExactSession || (result.activatedApp && !result.needsAccessibilityPermission) {
                self.onRequestCollapse?()
            }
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
