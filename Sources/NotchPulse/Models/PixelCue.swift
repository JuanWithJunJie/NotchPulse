import Foundation

/// The second attack in the glass sound coincides with the key pose.
enum PixelCue: String, CaseIterable {
    case expand, collapse, click, stepDone, taskCompleted, approval, allow, deny, heart, star, encore, failure

    var accent: TimeInterval {
        switch self {
        case .approval: return 0.20
        case .taskCompleted: return 0.24
        case .encore, .failure: return 0.20
        case .heart: return 0.28
        case .star: return 0.32
        default: return 0.08
        }
    }

    var isSurprise: Bool { self == .heart || self == .star || self == .encore }

    var isAlert: Bool { self == .approval || self == .taskCompleted }

    func isAudible(enabled: Bool, alertsOnly: Bool, preview: Bool) -> Bool {
        enabled && (isAlert || !alertsOnly || preview)
    }

    var activity: SessionActivityState {
        switch self {
        case .approval: return .waitingApproval
        case .taskCompleted: return .completed
        case .click: return .running
        case .failure: return .error
        default: return .idle
        }
    }
}

struct PixelReaction: Equatable {
    let cue: PixelCue
    let start: Date
    let sessionID: String?

    init(_ cue: PixelCue, sessionID: String? = nil, start: Date = .now) {
        self.cue = cue
        self.sessionID = sessionID
        self.start = start
    }

    // A finite timeline keeps the final pose still, even on a pinned panel.
    enum Phase: Int, CaseIterable { case prepare, lift, accent, sustain, release, rest }

    private var offsets: [TimeInterval] {
        let beat = cue.accent
        if cue == .click { return [0, 0.04, beat, 0.14, 0.20, 0.28] }
        return [0, beat * 0.5, beat, beat + 0.12, beat + 0.36, beat + 0.54]
    }

    func dates(reduced: Bool) -> [Date] {
        let sequence = offsets
        return sequence.enumerated().compactMap { index, offset in
            if reduced && index != 0 && index != Phase.rest.rawValue { return nil }
            return start.addingTimeInterval(offset)
        }
    }

    func phase(at date: Date, reduced: Bool) -> Phase {
        let elapsed = date.timeIntervalSince(start)
        guard elapsed >= 0, let index = offsets.lastIndex(where: { $0 <= elapsed + 0.000_001 }),
              let phase = Phase(rawValue: index), phase != .rest else { return .rest }
        return reduced ? .accent : phase
    }
}
