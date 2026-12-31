import Foundation

enum AgentSource: String, Codable, CaseIterable, Hashable {
    case antigravity = "Antigravity"
    case claudeCode = "Claude Code"
    case codex = "Codex"
    case deepseekHarness = "DeepSeek"
    case iTerm2 = "iTerm2"
    case webhook = "Webhook"

    var badgeColorHex: UInt32 {
        switch self {
        case .antigravity: return 0x4285F4     // Google Blue
        case .claudeCode: return 0xD97757      // Terracotta
        case .codex: return 0x10B981           // OpenAI Emerald
        case .deepseekHarness: return 0x4D6BFE // DeepSeek Royal Blue
        case .iTerm2: return 0x4B5563          // Slate gray
        case .webhook: return 0x0EA5E9         // Sky blue
        }
    }
}

enum TaskStepStatus: String, Codable, Hashable {
    case pending
    case inProgress = "in_progress"
    case done
    case failed
    case skipped

    init(rawStatus: String) {
        switch rawStatus.lowercased() {
        case "in_progress", "inprogress", "running", "active":
            self = .inProgress
        case "done", "completed", "complete":
            self = .done
        case "failed", "error":
            self = .failed
        case "skipped", "cancelled":
            self = .skipped
        default:
            self = .pending
        }
    }
}

struct TaskStep: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var status: TaskStepStatus

    init(id: String = UUID().uuidString, title: String, status: TaskStepStatus) {
        self.id = id
        self.title = title
        self.status = status
    }
}

enum SessionActivityState: String, Codable, Hashable {
    case running
    case waitingApproval // Needs human input, question answer, or tool approval
    case idle
    case completed
    case error
}

struct PendingApproval: Identifiable, Codable, Hashable {
    var id: String
    var sessionId: String
    var title: String
    var detail: String
    var toolName: String?
    var targetApp: String?
    var isReadOnlyJump: Bool
    var createdAt: Date

    init(
        id: String = UUID().uuidString,
        sessionId: String,
        title: String,
        detail: String,
        toolName: String? = nil,
        targetApp: String? = nil,
        isReadOnlyJump: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sessionId = sessionId
        self.title = title
        self.detail = detail
        self.toolName = toolName
        self.targetApp = targetApp
        self.isReadOnlyJump = isReadOnlyJump
        self.createdAt = createdAt
    }
}

struct AgentSession: Identifiable, Codable, Hashable {
    var id: String
    var title: String
    var source: AgentSource
    var secondaryBadge: String?
    var promptPreview: String
    var currentAction: String
    var pendingHumanPrompt: String? // Question or approval waiting for user action
    var tasks: [TaskStep]
    var state: SessionActivityState
    var startedAt: Date
    var updatedAt: Date
    var jumpTargetApp: String
    var jumpWindowHint: String?
    var eventToken: String? = nil

    // A synchronous approval temporarily takes precedence over questions from parallel tools.
    struct HookQuestion: Codable, Hashable {
        let tool: String
        let callID: String?
        let prompt: String
    }
    var hookQuestions: [HookQuestion] = []

    mutating func restoreHookQuestion() {
        guard let question = hookQuestions.first else { return }
        state = .waitingApproval
        pendingHumanPrompt = question.prompt
        currentAction = "等待回答：\(question.prompt)"
    }

    var doneCount: Int { tasks.filter { $0.status == .done }.count }
    var inProgressCount: Int { tasks.filter { $0.status == .inProgress }.count }
    var pendingCount: Int { tasks.filter { $0.status == .pending }.count }
    var unfinishedCount: Int { tasks.filter { $0.status != .done && $0.status != .skipped }.count }

    /// Completed within the last 5 minutes — keeps celebratory animation briefly before settling calm.
    var isFreshlyCompleted: Bool {
        state == .completed && Date().timeIntervalSince(updatedAt) < 300
    }

    /// Honest recency relative to the session's last activity (updatedAt), not thread birth (startedAt).
    var recencyText: String {
        // iTerm reports current processing status, not the time its input became idle.
        if source == .iTerm2 && state == .idle { return "空闲" }
        let seconds = max(0, Int(Date().timeIntervalSince(updatedAt)))
        if state == .running && seconds < 120 {
            return "运行中"
        }
        if seconds < 60 { return "刚刚" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m前" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)h前" }
        let days = hours / 24
        return "\(days)d前"
    }

    var elapsedText: String {
        let seconds = max(0, Int(Date().timeIntervalSince(startedAt)))
        if seconds < 60 { return "\(seconds)s" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)m" }
        let hours = minutes / 60
        let remMin = minutes % 60
        return "\(hours)h\(remMin)m"
    }
}

struct QuotaBucketDetail: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var window: String           // "5h" or "weekly"
    var remainingFraction: Double // 0.0 ... 1.0
    var resetTime: Date?
    var resetCountdown: String

    var remainingPercent: Int {
        max(0, min(100, Int((remainingFraction * 100.0).rounded())))
    }

    var usedPercent: Int {
        max(0, min(100, 100 - remainingPercent))
    }
}

struct QuotaGroupDetail: Identifiable, Codable, Hashable {
    var id: String { name }
    var name: String
    var buckets: [QuotaBucketDetail]
}

struct QuotaWindow: Codable, Hashable {
    var label: String
    var percentUsed: Int?         // Official used % (0...100)
    var percentRemaining: Int?    // Official remaining % (0...100)
    var displayValue: String      // Fallback formatted text when non-percentage
    var resetCountdown: String
}

struct QuotaSnapshot: Codable, Hashable {
    var shortWindow: QuotaWindow
    var longWindow: QuotaWindow
    var groups: [QuotaGroupDetail]
    var provider: AgentSource     // Provider logo displayed beside quota (Antigravity / Claude Code / Codex / DeepSeek)
    var sourceLabel: String       // e.g. "Antigravity 官方额度" or "本地实测 Token"
    var isOfficial: Bool
    var lastUpdated: Date

    static let initial = QuotaSnapshot(
        shortWindow: QuotaWindow(label: "5h", percentUsed: nil, percentRemaining: nil, displayValue: "--", resetCountdown: ""),
        longWindow: QuotaWindow(label: "7d", percentUsed: nil, percentRemaining: nil, displayValue: "--", resetCountdown: ""),
        groups: [],
        provider: .antigravity,
        sourceLabel: "暂无额度数据",
        isOfficial: false,
        lastUpdated: Date()
    )
}

enum ApprovalDecision: String, Codable {
    case allow
    case deny
}

struct PeekEvent: Identifiable, Equatable {
    let id = UUID()
    let icon: String
    let message: String
    let accentHex: UInt32
}

extension SessionActivityState {
    var displayPriority: Int {
        switch self {
        case .waitingApproval: return 4
        case .running: return 3
        case .error: return 2
        case .completed, .idle: return 1
        }
    }
}

extension AgentSession {
    func precedes(_ other: AgentSession) -> Bool {
        if state.displayPriority != other.state.displayPriority {
            return state.displayPriority > other.state.displayPriority
        }
        if updatedAt != other.updatedAt { return updatedAt > other.updatedAt }
        return id < other.id
    }

    /// Apply the per-source limit after prioritizing unresolved requests, matching the HUD.
    static func visibleSessions(_ sessions: [AgentSession], limit: Int = 4) -> [AgentSession] {
        Array(sessions.sorted { $0.precedes($1) }.prefix(limit))
    }
}
