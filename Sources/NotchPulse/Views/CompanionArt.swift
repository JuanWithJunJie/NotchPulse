import Foundation

/// The row colour identifies the source. Keep status symbols, eyes and props
/// independent so that changing state never changes an agent's identity.
struct CompanionPalette {
    let body: UInt32
    let light: UInt32
    let shade: UInt32
}

extension AgentSource {
    var companionPalette: CompanionPalette {
        switch self {
        case .codex: return .init(body: 0x3DD9A6, light: 0x9AF2CF, shade: 0x16866F)
        case .antigravity: return .init(body: 0xB68AFF, light: 0xDCC0FF, shade: 0x7754C9)
        case .claudeCode: return .init(body: 0xFF8762, light: 0xFFC1A0, shade: 0xC24E39)
        case .deepseekHarness: return .init(body: 0x529FFF, light: 0xA0D8FF, shade: 0x325CCA)
        case .iTerm2: return .init(body: 0xF7C34D, light: 0xFFE59C, shade: 0xB17C24)
        case .webhook: return .init(body: 0xF277B9, light: 0xFFC0E2, shade: 0xBB4381)
        }
    }
}

/// One 22 pt tile at native menu-bar scale. Each word stores 0xRRGGBBAA.
/// Drawing in whole cells keeps hands, signs and faces sharp at any display scale.
struct CompanionArt {
    static let side = 22
    private(set) var pixels = [UInt32](repeating: 0, count: side * side)

    private let ink: UInt32 = 0x221C26
    private let ivory: UInt32 = 0xFFF8E3
    private let shadow: UInt32 = 0xD8CDBD
    private let peach: UInt32 = 0xFF9782
    private let red: UInt32 = 0xEC4842
    private let gold: UInt32 = 0xFFDA62
    private let blue: UInt32 = 0x76DDF0
    private var dx = 0
    private var dy = 0

    private let palette: CompanionPalette?
    private let state: SessionActivityState
    private let frame: Int
    private var beat: Int { (frame / 2) % 2 }
    private var blink: Bool { frame == 10 || frame == 11 || frame == 42 }
    private var asleep: Bool { state == .idle }
    private var working: Bool { state == .running }
    private var waiting: Bool { state == .waitingApproval }
    private var done: Bool { state == .completed }
    private var failed: Bool { state == .error }
    private var hop: Int {
        let step = frame % 24
        return done && step < 8 ? [0, 1, 3, 4, 4, 2, 1, 0][step] : 0
    }

    init(_ companion: Companion, state: SessionActivityState, frame: Int, effect: PixelCue? = nil,
         source: AgentSource? = nil) {
        self.palette = source?.companionPalette
        self.state = state
        self.frame = max(0, frame) % 48
        switch companion {
        case .onigiri: drawOnigiri()
        case .puffer: drawPuffer()
        case .octopus: drawOctopus()
        case .radish: drawRadish()
        }
        dx = 0
        dy = 0
        if done && self.frame % 24 < 11 {
            spark(2, 6 - self.frame % 24 / 4, gold)
            spark(19, 9 - self.frame % 24 / 2, ivory)
        }
        switch effect {
        case .heart:
            pattern(14, 0, [".pp.pp.", "ppppppp", "pwppppp", ".ppppp.", "..ppp..", "...p..."],
                    ["p": 0xFF669B, "w": ivory])
        case .star:
            spark(17, 3, 0xC6ABFF)
            spark(13, 5, 0x9571FD)
            dot(11, 6, ivory)
        case .encore:
            switch companion {
            case .onigiri: // Shades and a tiny gold briefcase.
                box(16, 15, 6, 5, 0xC27432)
                box(17, 14, 4, 1, gold)
                box(16, 16, 6, 1, gold)
                dot(19, 17, ivory)
            case .puffer:
                for x in [2, 12, 17] {
                    let y = (x + 24 - self.frame % 22) % 9
                    box(x, y, 2, 2, blue)
                    dot(x, y, ivory)
                }
            case .octopus:
                spark(4, 3, gold)
                spark(18, 5, blue)
            case .radish:
                spark(6, 7, gold)
                spark(17, 2, gold)
            }
        default: break
        }
    }

    private mutating func dot(_ x: Int, _ y: Int, _ color: UInt32) {
        let col = x + dx, row = y + dy
        guard (0..<Self.side).contains(col), (0..<Self.side).contains(row) else { return }
        pixels[row * Self.side + col] = (color << 8 | 0xFF).bigEndian
    }

    private mutating func box(_ x: Int, _ y: Int, _ width: Int, _ height: Int, _ color: UInt32) {
        for j in y..<(y + height) {
            for i in x..<(x + width) { dot(i, j, color) }
        }
    }

    private mutating func pattern(_ x: Int, _ y: Int, _ rows: [String], _ colors: [Character: UInt32]) {
        for (j, row) in rows.enumerated() {
            for (i, symbol) in row.enumerated() {
                if let color = colors[symbol] { dot(x + i, y + j, color) }
            }
        }
    }

    private mutating func spark(_ x: Int, _ y: Int, _ color: UInt32) {
        box(x - 1, y, 3, 1, color)
        box(x, y - 1, 1, 3, color)
        dot(x, y, ivory)
    }

    private mutating func snooze(_ x: Int, _ y: Int) {
        pattern(x, y - frame / 8 % 2, ["###", "..#", ".#.", "#..", "###"], ["#": 0xB7C5F2])
    }

    private mutating func eyes(_ x: Int, _ y: Int, _ spacing: Int, wide: Bool = false) {
        for col in [x, x + spacing] {
            if asleep || blink {
                box(col - 1, y + 1, 3, 1, ink)
            } else if failed {
                pattern(col - 1, y - 1, ["X.X", ".X.", "X.X"], ["X": ink])
            } else if done {
                pattern(col - 1, y, [".X.", "X.X"], ["X": ink])
            } else if wide {
                box(col - 1, y - 1, 3, 4, ivory)
                box(col, y, 2, 2, ink)
                dot(col + 1, y, ivory)
            } else {
                box(col, y, 1, 2, ink)
            }
        }
    }

    private mutating func drawOnigiri() {
        let sign = waiting && (6...43).contains(frame)
        dx = sign ? -2 : 0
        dy = 1 - hop + (asleep ? 2 : working ? beat : 0)
        if !asleep {
            box(7, 17, 2, 2, palette?.shade ?? shadow)
            box(13, 17, 2, 2, palette?.shade ?? shadow)
        }
        pattern(2, 3, [
            ".......wwww.......", ".....wwwwwwww.....", "....wwwwwwwwww....",
            "...wwwwwwwwwwww...", "...wwwwwwwwwwww...", "..wwwwwwwwwwwwww..",
            "..wwwwwwwwwwwwww..", ".wwwwwwwwwwwwwwww.", ".wwwwwwwwwwwwwwww.",
            "wwwwwwwwwwwwwwwwww", "wwwwwwwwwwwwwwwwww", "wwwwwgggwwgggwwwww",
            "swwwwgbbrrbbgwwwws", ".ssssgbbrrbbgssss.", ".....gggrrggg....."
        ], ["w": failed ? (palette?.body ?? 0xECAA67) : (palette?.light ?? ivory),
            "s": failed ? (palette?.shade ?? 0xBF6D32) : (palette?.body ?? shadow),
            "g": 0x49505C, "b": 0x31313A, "r": palette?.body ?? 0xF75145])
        for x in [5, 14] { box(x, 12, 3, 1, peach) }
        if done {
            box(4, 8, 14, 1, ink)
            for x in [5, 12] {
                box(x, 9, 5, 2, ink)
                box(x + 1, 11, 3, 1, ink)
                dot(x + 2, 9, ivory)
                dot(x + 1, 10, ivory)
            }
            if (6..<10).contains(frame % 24) { spark(16, 8, gold) }
        } else if waiting || asleep {
            for x in [6, 13] {
                box(x, 9, 3, 1, ink)
                if !blink && !asleep { dot(x + 2, 10, ink) }
            }
            box(10, 12, 2, 1, ink)
        } else {
            eyes(7, 9, 7)
            box(10, 12, 2, 1, ink)
            if working {
                dot(6, 7, ink)
                box(7, 8, 2, 1, ink)
                box(13, 8, 2, 1, ink)
                dot(15, 7, ink)
            }
        }
        if working {
            box(3, 15 - beat, 3, 2, shadow)
            box(16, 14 + beat, 3, 2, shadow)
        }
        if failed {
            for i in 0..<4 { box(7 + 3 * i, i % 2, 1, 2 + beat, 0xACCAFF) }
        }
        dx = 0
        dy = 0
        if sign {
            dy = max(0, 9 - frame, frame - 40)
            box(17, 8, 1, 8, 0xCD9D69)
            box(16, 14, 3, 2, ivory)
            box(13, 1, 9, 9, 0xCA975C)
            box(14, 2, 7, 7, gold)
            pattern(15, 3, [".###.", "#...#", "...#.", "..#..", ".....", "..#.."], ["#": ink])
        }
        if asleep { snooze(17, 2) }
    }

    private mutating func drawPuffer() {
        let puff: Int
        if waiting {
            switch frame {
            case 6..<10, 36..<39: puff = 1
            case 10..<14, 33..<36: puff = 2
            case 14..<33: puff = 3
            default: puff = 0
            }
        } else { puff = done ? 1 : 0 }

        let cx = 10, cy = 12 - hop + (failed ? 3 : asleep ? 2 : working ? beat : 0)
        let rx = 6 + puff, ry = failed ? 3 : 5 + puff
        let shell: UInt32 = palette?.body ?? 0xFFA047
        for x in [cx - rx - 1, cx + rx - 1] {
            box(x, cy, 3, 3, palette?.shade ?? 0xED742D)
            box(x, cy + beat, 3, 1, gold)
        }
        if !asleep && !failed {
            for i in 0..<12 {
                let a = Double(i) * .pi / 6
                let x = cx + Int(floor(Double(rx) * sin(a) + 0.5))
                let y = cy + Int(floor(Double(ry) * cos(a) + 0.5))
                box(x - 1, y - 1, 3, 3, shell)
                if puff > 0 { dot(x + Int((2 * sin(a)).rounded()), y + Int((2 * cos(a)).rounded()), gold) }
            }
        }
        for j in -ry...ry {
            let t = Double(j) / (Double(ry) + 0.35)
            let half = Int((Double(rx) * sqrt(1 - t * t)).rounded())
            box(cx - half, cy + j, 2 * half + 1, 1, j > 0 ? (palette?.light ?? 0xFFE9A8) : shell)
        }
        for x in [cx - 3, cx + 2] { box(x, cy - ry + 2, 2, 1, palette?.shade ?? 0xCD5A34) }
        box(cx, cy - ry + 1, 2, 1, palette?.shade ?? 0xCD5A34)
        let distance = puff >= 2 ? 5 : 3
        eyes(cx - distance, cy - 1, 2 * distance, wide: puff > 1)
        for x in [cx - distance - 1, cx + distance] { box(x, cy + 2, 2, 1, 0xFA7D61) }
        box(cx - 1, cy + 1, 3, 2, 0xDB572D)
        dot(cx, cy + 1, ink)
        if done { box(cx - 1, cy + 1, 3, 1, ink) }
        if puff == 3 && frame % 6 < 3 {
            box(18, 1, 1, 2, red)
            box(17, 2, 2, 1, red)
            box(20, 4, 2, 1, red)
            dot(20, 5, red)
        }
        if working || waiting && frame >= 37 {
            let u = frame % 10
            box(16 + u / 4, 7 - u / 2, 2, 2, blue)
            dot(16 + u / 4, 7 - u / 2, ivory)
        }
        if asleep { snooze(15, 4) }
    }

    private mutating func drawOctopus() {
        let face: UInt32 = palette?.body ?? 0xFF7462
        let shade: UInt32 = palette?.shade ?? 0xCC414B
        let light: UInt32 = palette?.light ?? 0xFFA17B
        dy = (asleep ? 3 : working ? beat : 0) - hop
        pattern(4, 3, [
            "....ffffff....", "..ffllffffff..", ".ffllffffffff.", ".ffffffffffff.",
            "ffffffffffffff", "ffffffffffffff", "ffffffffffffff", "ffffffffffffff",
            ".ffffffffffff.", ".sffffffffffs.", "..ssffffffss.."
        ], ["f": face, "l": light, "s": shade])
        for x in [6, 14] { box(x, 10, 2, 1, light) }
        box(4, 6, 14, 2, ivory)
        box(10, 6, 2, 2, red)
        box(2, 5, 2, 3, ivory)
        box(1, 4 + beat, 2, 1, ivory)
        box(0, 7 + beat, 3, 1, ivory)
        eyes(7, 9, 7)
        box(9, 11, 4, 2, 0xB22B3C)
        box(10, 11, 2, 1, ink)
        dy = 0
        for side in 0...1 {
            func flip(_ x: Int, _ width: Int) -> Int { side == 0 ? x : 22 - x - width }
            for hand in 0..<4 {
                let x = hand * 3
                let lift = working && (frame + side + hand) % 3 == 0 ? 2 : 0
                let y: Int
                if hand == 0 && waiting { y = 7 }
                else if done { y = 8 + hand * 2 }
                else if working && hand == 0 { y = 10 + beat * 2 }
                else { y = 15 - lift }
                box(flip(x + 1, 3), 13 - hop, 3, 1, shade)
                box(flip(x, 2), min(y, 13 - hop), 2, abs(y - 13 + hop) + 2, face)
                dot(flip(x, 1), y + 1, light)
            }
        }
        if !done {
            box(1, 17, 20, 3, 0x626982)
            box(2, 17, 18, 2, 0xA4B3C4)
            for i in 0..<9 { dot(3 + 2 * i, 17, working && i == frame % 9 ? gold : 0x454B66) }
            if working {
                for i in [2, 8, 13, 19] where (i + frame) % 5 == 0 { box(i, 15, 1, 2, ivory) }
            }
        }
        if failed {
            for i in 0..<3 { box(6 + i * 4, 1 + (frame + i) / 2 % 2, 1, 2, 0xA3BEF8) }
        }
        if waiting {
            box(19, 2, 2, 3, gold)
            box(19, 6, 2, 1, gold)
        }
        if asleep { snooze(18, 1) }
    }

    private mutating func drawRadish() {
        // Leave the shoes visible even when the leaves disappear into the notch.
        let stuck = failed && (6..<38).contains(frame)
        let rise = stuck ? min(12, (frame - 5) * 3, (38 - frame) * 3) : 0
        dy = (asleep ? 2 : working ? beat : 0) - rise - hop
        dx = stuck ? beat : 0
        pattern(4, 0, [
            "......gg......", "..gg..gg...gg.", "..gGg.gg..ggg.", "...gGgGg.gGg..",
            "....gGGggG....", "......GG......", "....wwwwww....", "..wwwwwwwwww..",
            ".wwwwwwwwwwww.", ".wwwwwwwwwwww.", ".wwwwwwwwwwww.", ".wwwwwwwwwwww.",
            "..wwwwwwwwww..", "...wwwwwwww...", "...swwwwwws...", "....sswwss....",
            ".....ssss.....", "......ww......"
        ], ["w": palette?.light ?? 0xF4F3CE, "s": palette?.body ?? 0xB8D9B3,
            "g": palette?.body ?? 0x83DB71, "G": palette?.shade ?? 0x399968])
        eyes(8, 9, 5)
        box(10, 12, 2, 1, ink)
        box(6, 11, 2, 1, peach)
        box(14, 11, 2, 1, peach)
        box(6, 13, 10, 1, 0xF04F47)
        box(4, 14, 4, 1, 0xF04F47)
        box(1, 13 + beat, 4, 1, 0xF04F47)
        if working {
            box(1, 8, 3, 1, blue)
            box(0, 10, 2, 1, blue)
        }
        let leg = stuck ? 4 : 0
        let kick = working || stuck ? (beat == 1 ? 1 : -1) : 0
        for (x, direction) in [(7, 1), (12, -1)] {
            let y = 17 + leg + direction * kick
            let edge = direction == 1 ? x - 1 : x
            box(x, 16, 2, leg + 2, ivory)
            // The shoes remain visible even when this pose is tucked into the notch.
            box(x, y, 2, 2, palette?.body ?? red)
            box(edge, y + 1, 3, 1, palette?.body ?? red)
            box(edge, y + 2, 3, 1, ivory)
        }
        dx = 0
        dy = 0
        if rise == 12 {
            box(beat == 1 ? 3 : 17, 3, 2, 1, gold)
            dot(beat == 1 ? 4 : 16, 5, gold)
        }
        if waiting {
            box(18, 2, 2, 3, gold)
            box(18, 6, 2, 1, gold)
        }
        if asleep { snooze(2, 4) }
        if failed && frame >= 38 {
            spark(3, 6, gold)
            spark(18, 4, gold)
        }
    }
}
