import SwiftUI

/// Short reactions use the same frames as the ambient cycle. A static tile
/// always shows the readable pose, including the sign and the inflated fish.
struct CompanionPose: Equatable {
    let activity: SessionActivityState
    var frame = 19
    var effect: PixelCue?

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

struct PixelMascotView: View {
    let state: SessionActivityState
    var size: CGFloat = 24
    var calm = false
    var animated = true
    var reaction: PixelReaction?
    var demo = false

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
        if animated && !reduceMotion && !calm && (demo || state == .running || state == .idle ||
            (state == .error && model.companion == .radish) ||
            (state == .waitingApproval && model.companion == .puffer)) {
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

    private var cadence: TimeInterval {
        if state == .idle { return 1.2 }
        if demo { return 0.10 }
        if state == .waitingApproval { return 0.32 }
        if state == .running && model.companion == .octopus &&
            model.sessions.filter({ $0.state == .running }).count >= 5 { return 0.10 }
        return 0.20
    }

    private func sprite(_ pose: CompanionPose) -> some View {
        PixelSprite(companion: model.companion, pose: pose, size: size)
    }
}

struct PixelSprite: View {
    let companion: Companion
    let pose: CompanionPose
    let size: CGFloat

    // Cache only rendered frames. Each is 1.9 KB, independent of output scale.
    private static let frames: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        cache.countLimit = 240
        return cache
    }()

    static func image(for companion: Companion, pose: CompanionPose) -> CGImage? {
        let key = "\(companion.rawValue):\(pose.activity.rawValue):\(pose.frame):\(pose.effect?.rawValue ?? "-")" as NSString
        if let image = frames.object(forKey: key) { return image }
        let side = CompanionArt.side
        let art = CompanionArt(companion, state: pose.activity, frame: pose.frame, effect: pose.effect)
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
        if let image = Self.image(for: companion, pose: pose) {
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
    @State private var surprise: PixelReaction?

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
            if state.soundEnabled { SoundService.shared.play(cue) }
        } label: {
            PixelMascotView(state: activity, size: size, reaction: latest, demo: demo)
                .frame(width: size + 8, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("和\(state.companion.name)打招呼")
        .accessibilityHint(next == .heart ? "点一下看爱心" : next == .star ? "再点一下看流星" : "再点一下看专属彩蛋")
        .help("点一下，和\(state.companion.name)打招呼")
        .onChange(of: state.companion) { _, _ in surprise = nil }
    }
}
