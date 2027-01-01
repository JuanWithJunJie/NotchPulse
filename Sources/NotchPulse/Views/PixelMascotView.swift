import SwiftUI

/// Expressive 11x9 pixel-art companion with distinct multi-frame animations for:
/// - running: energetic blue bounce, scanning eyes, alternating feet & floating work sparks
/// - waitingApproval (问询/待处理): amber jumping wave, wide eyes & blinking alert pixel badge
/// - completed (完成): emerald happy ^ ^ smiling eyes, raised victory arms & twinkling stars
/// - error: coral shake with X eyes
/// - idle: gentle calm breathing & occasional blink
struct PixelMascotView: View {
    let state: SessionActivityState
    var size: CGFloat = 24
    var calm: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var bodyColor: Color {
        switch state {
        case .running: return Color(red: 0.36, green: 0.66, blue: 1.0)
        case .waitingApproval: return Color(red: 0.98, green: 0.74, blue: 0.24)
        case .completed: return Color(red: 0.24, green: 0.86, blue: 0.56)
        case .error: return Color(red: 0.96, green: 0.38, blue: 0.40)
        case .idle: return Color(red: 0.58, green: 0.64, blue: 0.74)
        }
    }

    private var accentColor: Color {
        switch state {
        case .running: return Color(red: 0.62, green: 0.88, blue: 1.0)
        case .waitingApproval: return Color(red: 1.0, green: 0.92, blue: 0.55)
        case .completed: return Color(red: 0.72, green: 1.0, blue: 0.84)
        case .error: return Color(red: 1.0, green: 0.72, blue: 0.72)
        case .idle: return Color.white.opacity(0.75)
        }
    }

    // Pixel legend:
    // 0 = empty, 1 = primary body, 2 = bright white eyes/highlight, 3 = accent sparkle/badge
    private func grid(frame: Int) -> [[Int]] {
        let f4 = frame % 4

        switch state {
        case .running:
            // 4-frame lively bounce + scanning eyes + alternating little feet + floating cyan sparks
            switch f4 {
            case 0:
                return [
                    [0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 1, 1, 2, 1, 1, 1, 2, 1, 1, 0],
                    [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                    [0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
                ]
            case 1:
                return [
                    [0, 0, 0, 1, 0, 0, 0, 1, 0, 3, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 1, 1, 1, 2, 1, 1, 1, 2, 1, 0],
                    [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
                ]
            case 2:
                return [
                    [0, 0, 0, 0, 0, 3, 0, 0, 0, 0, 0],
                    [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 1, 1, 1, 2, 1, 1, 1, 2, 1, 0],
                    [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
                ]
            default:
                return [
                    [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 3],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 1, 2, 1, 1, 1, 2, 1, 1, 1, 0],
                    [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
                ]
            }

        case .waitingApproval:
            // 4-frame asking/attention animation: raised waving arms + blinking '?' / '!' pixel spark
            let spark = (f4 % 2 == 0) ? 3 : 0
            if f4 == 0 || f4 == 2 {
                return [
                    [0, 0, 0, 0, 0, 0, 0, 0, 3, 3, 0],
                    [0, 0, 0, 1, 0, 0, 0, 1, 0, 3, 0],
                    [1, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [1, 1, 1, 2, 1, 1, 1, 2, 1, 1, 1],
                    [0, 1, 1, 2, 1, 1, 1, 2, 1, 1, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
                ]
            } else {
                return [
                    [0, 0, 0, 1, 0, 0, 0, 1, 0, spark, 0],
                    [1, 0, 1, 1, 1, 1, 1, 1, 1, 0, 1],
                    [0, 1, 1, 2, 1, 1, 1, 2, 1, 1, 0],
                    [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
                ]
            }

        case .completed:
            if calm {
                // Serene resting emerald companion for older completed sessions: no jumping or flashing stars.
                let blink = (frame % 22 == 21)
                let eye = blink ? 1 : 2
                return [
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 1, 1, eye, 1, 1, 1, eye, 1, 1, 0],
                    [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
                ]
            }
            // 4-frame happy celebration: smiling ^ ^ eyes + victory arms + twinkling stars!
            if f4 == 0 || f4 == 2 {
                let s1 = (f4 == 0) ? 3 : 0
                let s2 = (f4 == 2) ? 3 : 0
                return [
                    [s1, 0, 0, 0, 0, s2, 0, 0, 0, 0, s1],
                    [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
                    [1, 0, 1, 1, 1, 1, 1, 1, 1, 0, 1],
                    [0, 1, 1, 2, 1, 1, 1, 2, 1, 1, 0],
                    [0, 1, 2, 1, 2, 1, 2, 1, 2, 1, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
                ]
            } else {
                return [
                    [0, 3, 0, 1, 0, 0, 0, 1, 0, 3, 0],
                    [1, 0, 1, 1, 1, 1, 1, 1, 1, 0, 1],
                    [0, 1, 1, 2, 1, 1, 1, 2, 1, 1, 0],
                    [0, 1, 2, 1, 2, 1, 2, 1, 2, 1, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
                ]
            }

        case .error:
            return [
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
                [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                [0, 1, 2, 1, 2, 1, 2, 1, 2, 1, 0],
                [0, 1, 1, 2, 1, 1, 1, 2, 1, 1, 0],
                [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                [0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
            ]

        case .idle:
            let blink = (frame % 14 == 13)
            let eye = blink ? 1 : 2
            return [
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
                [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                [0, 1, 1, eye, 1, 1, 1, eye, 1, 1, 0],
                [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0],
                [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                [0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
            ]
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.24, paused: reduceMotion || state == .error)) { timeline in
            sprite(frame: reduceMotion ? 0 : Int(timeline.date.timeIntervalSinceReferenceDate / 0.24))
        }
    }

    private func sprite(frame: Int) -> some View {
        Canvas { context, canvasSize in
            let matrix = grid(frame: frame)
            let rows = matrix.count
            let cols = matrix[0].count
            let cellW = canvasSize.width / CGFloat(cols)
            let cellH = canvasSize.height / CGFloat(rows)
            let pixelSize = min(cellW, cellH)
            let offsetX = (canvasSize.width - pixelSize * CGFloat(cols)) / 2
            let offsetY = (canvasSize.height - pixelSize * CGFloat(rows)) / 2

            for r in 0..<rows {
                for c in 0..<cols {
                    let val = matrix[r][c]
                    guard val > 0 else { continue }
                    let rect = CGRect(
                        x: offsetX + CGFloat(c) * pixelSize + 0.25,
                        y: offsetY + CGFloat(r) * pixelSize + 0.25,
                        width: max(0.8, pixelSize - 0.5),
                        height: max(0.8, pixelSize - 0.5)
                    )
                    let fill: Color
                    switch val {
                    case 2: fill = .white
                    case 3: fill = accentColor
                    default: fill = bodyColor
                    }
                    context.fill(Path(roundedRect: rect, cornerRadius: 0.6), with: .color(fill))
                }
            }
        }
        .frame(width: size, height: size * 0.84)
        .shadow(color: bodyColor.opacity((state == .idle || calm) ? 0.20 : 0.55), radius: (state == .idle || calm) ? 3.5 : 5, x: 0, y: 0)
    }
}
