import SwiftUI

/// Short reactions use the same frames as the ambient cycle. A static tile
/// always shows the readable pose, including the sign and the inflated fish.
struct CompanionPose: Equatable {
    let activity: SessionActivityState
    var frame = 19
    var effect: PixelCue?
    var lift: CGFloat = 0

    static func reaction(_ cue: PixelCue, phase: PixelReaction.Phase, companion: Companion) -> Self {
        let activity: SessionActivityState
        if cue == .encore {
            switch companion {
            case .onigiri: activity = .completed
            case .puffer: activity = .waitingApproval
            case .octopus: activity = .running
            case .radish: activity = .error
            }
        } else if cue == .heart || cue == .star {
            activity = .completed
        } else {
            activity = cue.activity
        }
        let frames: [Int]
        switch activity {
        case .completed: frames = [0, 1, 3, 6, 8, 19]
        case .waitingApproval: frames = [0, 7, 15, 18, 20, 19]
        case .error: frames = [0, 7, 14, 16, 18, 19]
        case .running, .idle: frames = [0, 2, 10, 13, 15, 19]
        }
        let visible = phase == .accent || phase == .sustain || phase == .release
        return Self(activity: activity, frame: frames[phase.rawValue],
                    effect: visible && cue.isSurprise ? cue : nil)
    }
}

/// Row clocks are independent of expansion, hover and list order. Only the
/// sprite is invalidated by the clock. The session model never receives ticks.
struct SessionCompanionMotion {
    let source: AgentSource
    private let phase: Int

    init(sessionID: String, source: AgentSource) {
        self.source = source
        // Stable across launches and reordering. The illustration has 48 frames.
        phase = sessionID.utf8.reduce(0) { ($0 * 31 + Int($1)) % 48 }
    }

    static func interval(for activity: SessionActivityState, calm: Bool, fastTyping: Bool) -> TimeInterval {
        switch activity {
        case .running: return fastTyping ? 0.1 : 0.16
        case .waitingApproval: return 0.25
        case .error: return 0.24
        case .completed: return calm ? 1.2 : 0.8
        case .idle: return 1.2
        }
    }

    func pose(for activity: SessionActivityState, tick: Int) -> CompanionPose {
        let step = (tick + phase) % 48
        switch activity {
        case .completed, .idle:
            // Keep resting rows alive without repeating the completion jump or sparkles.
            let frame = activity == .idle ? (step % 2) * 8 : 19
            return CompanionPose(activity: activity, frame: frame, lift: step % 4 == 0 ? 1 : 0)
        case .running, .waitingApproval, .error:
            return CompanionPose(activity: activity, frame: step)
        }
    }
}

struct PixelMascotView: View {
    let state: SessionActivityState
    var size: CGFloat = 24
    var calm = false
    var reaction: PixelReaction?
    var demo = false
    var sessionMotion: SessionCompanionMotion?

    @EnvironmentObject private var model: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let reaction, reaction.phase(at: .now, reduced: reduceMotion) != .rest {
            TimelineView(.explicit(reaction.dates(reduced: reduceMotion))) { tick in
                let phase = reaction.phase(at: tick.date, reduced: reduceMotion)
                if phase == .rest {
                    ambient
                } else {
                    sprite(.reaction(reaction.cue, phase: phase, companion: model.companion))
                }
            }
            .id(reaction.start)
        } else {
            ambient
        }
    }

    @ViewBuilder private var ambient: some View {
        if reduceMotion {
            sprite(CompanionPose(activity: state))
        } else if let sessionMotion {
            let interval = SessionCompanionMotion.interval(for: state, calm: calm, fastTyping: fastTyping)
            TimelineView(.periodic(from: .now, by: interval)) { tick in
                let step = Int(tick.date.timeIntervalSinceReferenceDate / interval)
                sprite(sessionMotion.pose(for: state, tick: step))
            }
        } else if demo || state == .running || state == .idle ||
            (state == .error && model.companion == .radish) ||
            (state == .waitingApproval && model.companion == .puffer) {
            let interval = cadence
            TimelineView(.animation(minimumInterval: interval)) { tick in
                let time = tick.date.timeIntervalSinceReferenceDate
                let frame = state == .idle ? (Int(time / interval) % 2) * 8 : Int(time / interval) % 48
                sprite(CompanionPose(activity: state, frame: frame))
            }
        } else {
            sprite(CompanionPose(activity: state))
        }
    }

    private var fastTyping: Bool {
        state == .running && model.companion == .octopus &&
            model.sessions.lazy.filter { $0.state == .running }.prefix(5).count == 5
    }

    private var cadence: TimeInterval {
        if state == .idle { return 1.2 }
        if demo { return 0.10 }
        if state == .waitingApproval { return 0.32 }
        if fastTyping { return 0.10 }
        return 0.20
    }

    private func sprite(_ pose: CompanionPose) -> some View {
        PixelSprite(companion: model.companion, pose: pose, size: size, source: sessionMotion?.source)
            .offset(y: -pose.lift)
    }
}

struct PixelSprite: View {
    let companion: Companion
    let pose: CompanionPose
    let size: CGFloat
    var source: AgentSource?

    // Cache only rendered frames. Each is 1.9 KB, independent of output scale.
    private static let frames: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 384
        return cache
    }()

    static func image(for companion: Companion, pose: CompanionPose, source: AgentSource? = nil) -> CGImage? {
        let key = "\(source?.rawValue ?? "-"):\(companion.rawValue):\(pose.activity.rawValue):\(pose.frame):\(pose.effect?.rawValue ?? "-")" as NSString
        if let image = frames.object(forKey: key) { return image }
        let side = CompanionArt.side
        let art = CompanionArt(companion, state: pose.activity, frame: pose.frame, effect: pose.effect, source: source)
        let bytes = art.pixels.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: bytes as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        frames.setObject(image, forKey: key)
        return image
    }

    var body: some View {
        if let image = Self.image(for: companion, pose: pose, source: source) {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.none)
                .frame(width: size, height: size)
                .transaction { $0.animation = nil }
                .accessibilityHidden(true)
        }
    }
}

/// Only used in previews and the empty list. Never intercepts session or approval taps.
struct CompanionButton: View {
    @EnvironmentObject var state: AppState
    let size: CGFloat
    var preview: PixelReaction?
    var activity: SessionActivityState = .idle
    var demo = false
    var agent: AgentSource?
    @State private var surprise: PixelReaction?

    private var source: AgentSource { agent ?? state.islandSession?.source ?? .codex }
    private var name: String { state.softAgents ? source.softName : state.companion.name }

    private var latest: PixelReaction? {
        guard let surprise, surprise.start > (preview?.start ?? .distantPast) else { return preview }
        return surprise
    }

    private var next: PixelCue {
        switch surprise?.cue {
        case .heart: return .star
        case .star: return .encore
        default: return .heart
        }
    }

    var body: some View {
        Button {
            let cue = next
            surprise = PixelReaction(cue)
            state.play(cue, source: source)
        } label: {
            Group {
                if state.softAgents {
                    SoftMascotView(source: source, activity: demo ? activity : preview?.cue.activity ?? activity,
                                   size: size, reaction: latest)
                        .overlay(alignment: .topTrailing) {
                            if source == .claudeCode, let cue = surprise?.cue, latest == surprise {
                                Image(systemName: cue == .heart ? "heart.fill" : cue == .star ? "star.fill" : "crown.fill")
                                    .font(.system(size: size * 0.25))
                                    .foregroundStyle(cue == .heart ? Color.pink : Color.yellow)
                            }
                        }
                } else {
                    PixelMascotView(state: activity, size: size, reaction: latest, demo: demo)
                }
            }
            .frame(width: size + 8, height: size)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("和\(name)打招呼")
        .accessibilityHint(next == .heart ? "点一下看爱心" : next == .star ? "再点一下看流星" : "再点一下看专属彩蛋")
        .help("点一下，和\(name)打招呼")
        .onChange(of: source) { _, _ in surprise = nil }
        .onChange(of: state.companion) { _, _ in surprise = nil }
    }
}
