import Foundation

extension AgentSource {
    var softName: String {
        switch self {
        case .claudeCode: return "小螃蟹"
        case .codex: return "猫耳机甲"
        case .deepseekHarness: return "圆肚鲸"
        case .antigravity: return "双子星"
        case .iTerm2: return "口袋终端"
        case .webhook: return "信使"
        }
    }
}

extension SessionActivityState {
    var softColor: UInt32 {
        switch self {
        case .running: return 0x69B7FF
        case .waitingApproval: return 0xFFB85D
        case .completed: return 0x6FDDA9
        case .error: return 0xFF8387
        case .idle: return 0x98A4BA
        }
    }
}

/// A bounded, four-second cycle. Transient gestures never change the session colour.
struct SoftPose: Equatable {
    let source: AgentSource
    let activity: SessionActivityState
    var frame = 0
    var cue: PixelCue?
    var accent: Double = 0

    /// A cue changes how often we paint, never the speed or phase of the ambient cycle.
    var interval: TimeInterval? {
        guard let ambientInterval else { return nil }
        guard let cue else { return ambientInterval }
        return cue == .click || cue.isSurprise ? 1.0 / 30 : 0.05
    }

    private var ambientInterval: TimeInterval? {
        guard source != .claudeCode else { return nil }
        switch activity {
        case .running: return 0.05
        case .waitingApproval: return 0.1
        case .error: return 0.25
        case .completed, .idle: return 0.8
        }
    }

    func at(_ date: Date, phase: Int, reaction: PixelReaction?, reduced: Bool) -> Self {
        guard let interval = ambientInterval else { return self }
        var pose = self
        if !reduced {
            let tick = Int(date.timeIntervalSinceReferenceDate / interval)
            let count = activity == .idle || activity == .completed ? 8 : 80
            pose.frame = ((tick + phase) % count + count) % count
        }
        guard let reaction, reaction.phase(at: date, reduced: reduced) != .rest else { return pose }
        let delta = date.timeIntervalSince(reaction.start) - reaction.cue.accent
        let length = delta < 0 ? reaction.cue.accent : (reaction.cue == .click ? 0.2 : 0.54)
        let strength = max(0, 1 - abs(delta) / length)
        pose.cue = reaction.cue
        pose.accent = reduced ? 10 : strength * 10
        return pose
    }
}
