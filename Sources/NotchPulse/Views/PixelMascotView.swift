import SwiftUI

/// All poses share an 11 x 9 grid. The visor gives the eyes contrast even at menu bar size.
enum PixelPose: CaseIterable {
    case rest, blink, lookLeft, lookRight, crouch, lifted, smiling, celebrate, glint
    case listening, waving, concerned, wink, smallHeart, heart, trail, star, twinkle

    // + lit edge, # body, = shadow, v visor, o eye, * spark.
    var rows: [String] {
        switch self {
        case .rest, .blink, .lookLeft, .lookRight, .listening, .concerned, .wink:
            let eyes: String
            switch self {
            case .lookLeft: eyes = ".#ovvvovv#."
            case .lookRight: eyes = ".#vvovvvo#."
            case .wink: eyes = ".#vvvvvov#."
            case .blink: eyes = ".#vvvvvvv#."
            case .concerned: eyes = ".#vvovovv#."
            default: eyes = ".#vovvvov#."
            }
            let lowerEyes: String
            switch self {
            case .wink: lowerEyes = ".#oovvvov#."
            case .blink: lowerEyes = ".#oovvvoo#."
            case .concerned: lowerEyes = ".#vovvvov#."
            default: lowerEyes = eyes
            }
            let feet: String
            switch self {
            case .lookLeft: feet = "..==...=..."
            case .lookRight: feet = "...=...==.."
            default: feet = "..==...==.."
            }
            return [
                self == .listening ? ".........*." : "...........",
                "...+...+...", "..+++++++..", ".#########.", eyes, lowerEyes,
                self == .listening ? ".=#######+#" : ".=#######=.",
                "..=======..", feet
            ]
        case .crouch:
            return [
                "...........", "...........", "...+...+...", "..+++++++..", ".#########.",
                ".#vvvvvvv#.", ".#oovvvoo#.", "..#######..", "..==...==.."
            ]
        case .lifted:
            return [
                "...+...+...", "..+++++++..", ".#########.", ".#vovvvov#.", ".#vovvvov#.",
                ".=#######=.", "..=======..", "...=...=...", "..........."
            ]
        case .waving:
            return [
                ".*.+..+....", "..++++++..+", ".#######..+", ".#vovvov##.",
                ".#vovvov#..", ".=######=..", "..======...", "..=....=...", "..........."
            ]
        case .smiling, .celebrate, .glint:
            let up = self != .smiling
            let spark = self == .celebrate ? "*..+...+..*" : "...+.*.+..."
            return [
                up ? spark : "...........",
                up ? (self == .glint ? ".*+++++++*." : "..+++++++..") : "...+...+...",
                up ? ".#########." : "..+++++++..",
                up ? ".#vovvvov#." : ".#########.",
                up ? "+#ovovovo#+" : ".#vovvvov#.",
                up ? ".=#######=." : ".#ovovovo#.",
                up ? "..=======.." : ".=#######=.",
                up ? "..=.....=.." : "..=======..",
                up ? "..........." : "..==...==.."
            ]
        case .smallHeart:
            return [
                "...........", "...........", "....#.#....", "...#++##...", "...#####...",
                "....###....", ".....=.....", "...........", "..........."
            ]
        case .heart:
            return [
                "...........", "..++...++..", ".+oo+.+###.", ".+o######=.", ".########=.",
                "..######=..", "...####=...", "....##=....", ".....=....."
            ]
        case .trail:
            return [
                "...........", "...........", "...........", "...........", ".......*...",
                ".....*+o+..", "...+#..*...", ".==........", "..........."
            ]
        case .star:
            return [
                "......*....", ".....+o+...", "...++ooo++.", ".....+o+...", "...+#.*....",
                "..+#.......", ".#.........", "=..........", "..........."
            ]
        case .twinkle:
            return [
                "...........", "........*..", ".......*o*.", "........*..", "...........",
                ".....+.....", "..=........", "...........", "..........."
            ]
        }
    }

    static func reaction(_ cue: PixelCue, phase: PixelReaction.Phase) -> Self {
        let poses: [Self]
        switch cue {
        case .taskCompleted: poses = [.crouch, .lifted, .celebrate, .glint, .smiling, .smiling]
        case .approval: poses = [.lookRight, .listening, .waving, .listening, .waving, .listening]
        case .heart: poses = [.wink, .smallHeart, .heart, .heart, .smallHeart, .rest]
        case .star: poses = [.lookLeft, .trail, .star, .star, .twinkle, .rest]
        default: poses = [.rest, .crouch, .wink, .wink, .rest, .rest]
        }
        return poses[phase.rawValue]
    }
}

struct PixelMascotView: View {
    let state: SessionActivityState
    var size: CGFloat = 24
    var calm = false
    var animated = true
    var reaction: PixelReaction?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var restingPose: PixelPose {
        switch state {
        case .running, .idle: return .rest
        case .waitingApproval: return .listening
        case .completed: return calm ? .rest : .smiling
        case .error: return .concerned
        }
    }

    var body: some View {
        if let reaction, reaction.phase(at: .now, reduced: reduceMotion) != .rest {
            TimelineView(.explicit(reaction.dates(reduced: reduceMotion))) { tick in
                let phase = reaction.phase(at: tick.date, reduced: reduceMotion)
                if phase == .rest {
                    ambient
                } else {
                    sprite(.reaction(reaction.cue, phase: phase), activity: reaction.cue.activity)
                }
            }
            .id(reaction.start)
        } else {
            ambient
        }
    }

    @ViewBuilder private var ambient: some View {
        if animated && !reduceMotion && (state == .running || state == .idle) {
            TimelineView(.animation(minimumInterval: 0.20)) { tick in
                let frame = Int(tick.date.timeIntervalSinceReferenceDate * 5)
                let scan: [PixelPose] = [.rest, .lookRight, .lookRight, .rest, .rest, .lookLeft, .lookLeft, .rest]
                let blink: PixelPose = frame % 26 == 25 ? .blink : .rest
                sprite(state == .running ? scan[frame % scan.count] : blink, activity: state)
            }
        } else {
            sprite(restingPose, activity: state)
        }
    }

    private func sprite(_ pose: PixelPose, activity: SessionActivityState) -> some View {
        PixelSprite(pose: pose, activity: activity, size: size)
    }
}

struct PixelSprite: View {
    let pose: PixelPose
    let activity: SessionActivityState
    let size: CGFloat
    @Environment(\.displayScale) private var scale

    private var ink: (base: UInt32, light: UInt32, shade: UInt32) {
        switch pose {
        case .heart, .smallHeart: return (0xFF729F, 0xFFB6CE, 0xCC416D)
        case .trail, .star, .twinkle: return (0x9B84FF, 0xC1B6FF, 0x6753C7)
        default: break
        }
        switch activity {
        case .running: return (0x5CA8FF, 0xA5DBFF, 0x3774D4)
        case .waitingApproval: return (0xFABD3D, 0xFFE5A2, 0xCA7920)
        case .completed: return (0x3DDB8F, 0xA0F5CA, 0x19996B)
        case .error: return (0xF56166, 0xFFB2A9, 0xBA414D)
        case .idle: return (0x94A3BD, 0xDCE6F7, 0x60718E)
        }
    }

    var body: some View {
        let palette = ink
        return Canvas { context, bounds in
            // Snap both edges to backing pixels, so adjoining cells share one edge on 1x and 2x screens.
            let cell = min(bounds.width / 11, bounds.height / 9)
            func edge(_ index: Int) -> CGFloat {
                (CGFloat(index) * cell * scale).rounded() / scale
            }
            for (y, row) in pose.rows.enumerated() {
                for (x, pixel) in row.enumerated() {
                    let color: Color
                    switch pixel {
                    case "#": color = Color(hex: palette.base)
                    case "+": color = Color(hex: palette.light)
                    case "=": color = Color(hex: palette.shade)
                    case "v": color = Color(hex: 0x101623)
                    case "o", "*": color = .white
                    default: continue
                    }
                    let rect = CGRect(x: edge(x), y: edge(y),
                                      width: edge(x + 1) - edge(x), height: edge(y + 1) - edge(y))
                    context.fill(Path(rect), with: .color(color), style: FillStyle(antialiased: false))
                }
            }
        }
        .frame(width: size, height: size * 9 / 11)
        .accessibilityHidden(true)
    }
}

/// Play is confined to the empty state and Settings. No gesture competes with a session or approval.
struct CompanionButton: View {
    @EnvironmentObject var state: AppState
    let size: CGFloat
    var preview: PixelReaction?
    @State private var surprise: PixelReaction?

    private var latest: PixelReaction? {
        guard let surprise, surprise.start > (preview?.start ?? .distantPast) else { return preview }
        return surprise
    }

    var body: some View {
        Button {
            let cue: PixelCue = surprise?.cue == .heart ? .star : .heart
            surprise = PixelReaction(cue)
            if state.soundEnabled { SoundService.shared.play(cue) }
        } label: {
            PixelMascotView(state: .idle, size: size, reaction: latest)
                .frame(width: size + 8, height: size)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("和像素伙伴打招呼")
        .accessibilityHint(surprise?.cue == .heart ? "再点一下看流星" : "点一下看爱心")
        .help("点一下，和像素伙伴打招呼")
    }
}
