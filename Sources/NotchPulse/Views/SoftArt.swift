import CoreGraphics
import Foundation

/// Vector artwork in a 100-unit, top-left coordinate space. The session list
/// reuses small retina frames. Large settings previews share a capped cache.
struct SoftArt {
    private let ctx: CGContext
    private let pose: SoftPose
    private let large: Bool
    private static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    private static let cache: NSCache<NSString, CGImage> = {
        let frames = NSCache<NSString, CGImage>()
        frames.totalCostLimit = 12 * 1024 * 1024
        return frames
    }()

    static func image(_ pose: SoftPose, large: Bool) -> CGImage? {
        let side = large ? 160 : 64
        let key = "\(pose.source.rawValue)/\(pose.activity.rawValue)/\(side)/\(pose.frame)" as NSString
        if pose.cue == nil, let hit = cache.object(forKey: key) { return hit }
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let scale = CGFloat(side) / 112
        ctx.translateBy(x: CGFloat(side) / 2, y: CGFloat(side) / 2)
        ctx.scaleBy(x: scale, y: -scale)
        ctx.translateBy(x: -50, y: -50)
        SoftArt(ctx: ctx, pose: pose, large: large).draw()
        guard let result = ctx.makeImage() else { return nil }
        if pose.cue == nil { cache.setObject(result, forKey: key, cost: side * side * 4) }
        return result
    }

    private var tint: UInt32 { pose.activity.softColor }
    private var resting: Bool { pose.activity == .idle || pose.activity == .completed }
    private var time: CGFloat { resting ? 0 : CGFloat(pose.frame) / 80 * 2 * .pi }
    private var beat: CGFloat { CGFloat(pose.accent) / 10 }
    private var encore: CGFloat { pose.cue == .encore ? beat : 0 }
    private var energy: CGFloat {
        switch pose.activity {
        case .running: return 1
        case .waitingApproval: return 0.58
        case .error: return 0.32
        case .completed, .idle: return 0.16
        }
    }

    private func color(_ value: UInt32, shade: CGFloat = 0, alpha: CGFloat = 1) -> CGColor {
        func channel(_ shift: Int) -> CGFloat {
            let v = CGFloat((value >> shift) & 255) / 255
            return v * (1 - abs(shade)) + max(0, shade)
        }
        return CGColor(colorSpace: Self.space, components: [channel(16), channel(8), channel(0), alpha])!
    }

    private func layer(_ x: CGFloat = 0, _ y: CGFloat = 0, angle: CGFloat = 0,
                       pivot: CGPoint = CGPoint(x: 50, y: 50), scale: CGFloat = 1, _ body: () -> Void) {
        ctx.saveGState()
        ctx.translateBy(x: x + pivot.x, y: y + pivot.y)
        ctx.rotate(by: angle * .pi / 180)
        ctx.scaleBy(x: scale, y: scale)
        ctx.translateBy(x: -pivot.x, y: -pivot.y)
        body()
        ctx.restoreGState()
    }

    private func fill(_ path: CGPath, _ value: UInt32) {
        let bounds = path.boundingBoxOfPath
        let colors = [color(value, shade: 0.4), color(value), color(value, shade: -0.21)]
        guard let gradient = CGGradient(colorsSpace: Self.space, colors: colors as CFArray,
                                        locations: [0, 0.64, 1]) else { return }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.translateBy(x: bounds.minX, y: bounds.minY)
        ctx.scaleBy(x: bounds.width, y: bounds.height)
        let center = CGPoint(x: 0.36, y: 0.18)
        ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                               endRadius: 0.88, options: .drawsAfterEndLocation)
        ctx.restoreGState()
    }

    private func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ value: UInt32) {
        fill(CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h),
                    cornerWidth: r, cornerHeight: r, transform: nil), value)
    }

    private func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat,
                      _ value: UInt32, alpha: CGFloat = 1) {
        ctx.setFillColor(color(value, alpha: alpha))
        ctx.fillEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2))
    }

    private func line(_ points: [CGPoint], _ value: UInt32, width: CGFloat = 3.5) {
        ctx.setStrokeColor(color(value))
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addLines(between: points)
        ctx.strokePath()
    }

    private func eye(_ x: CGFloat, _ y: CGFloat, visor: Bool = false) {
        let ink = visor ? tint : UInt32(0x251F32)
        if pose.activity == .completed || pose.cue == .heart || pose.cue == .encore {
            line([.init(x: x-4, y: y+2), .init(x: x, y: y-2), .init(x: x+4, y: y+2)], ink)
        } else if pose.activity == .idle || (pose.frame >= 21 && pose.frame <= 23) {
            line([.init(x: x-3, y: y), .init(x: x+3, y: y)], ink)
        } else if pose.activity == .error {
            for s: CGFloat in [-3.5, 3.5] {
                line([.init(x: x-s, y: y-3.5), .init(x: x+s, y: y+3.5)], ink)
            }
        } else {
            box(x-4, y-(visor ? 8 : 5.5), 8, visor ? 16 : 11, 4, ink)
            if large && !visor { oval(x-1, y-2, 1.35, 1.35, 0xFFFFFF, alpha: 0.85) }
        }
    }

    private func draw() {
        // This is a still illustration, including during notifications and previews.
        if pose.source == .claudeCode { crab(); return }
        let jump = pose.cue == .taskCompleted || pose.cue?.isSurprise == true
        let dx = pose.cue == .failure ? beat * 5 * sin(beat * 14) : 0
        let lift = resting ? 2 * sin(CGFloat(pose.frame) * .pi / 4) : energy * 4 * sin(2 * time)
        let dy = lift - (jump ? 5 : 2) * beat
        let angle = pose.activity == .waitingApproval ? 10 + beat * 6 : 0
        layer(dx, dy, angle: angle, scale: 1 + (pose.cue == .click ? beat * 0.08 : 0)) {
            switch pose.source {
            case .codex: cat()
            case .deepseekHarness: whale()
            case .antigravity: twins()
            case .iTerm2: terminal()
            case .webhook: envelope()
            case .claudeCode: break
            }
        }
        if beat > 0 {
            if pose.cue == .heart {
                let heart = CGMutablePath()
                heart.move(to: .init(x: 50, y: 22))
                heart.addCurve(to: .init(x: 50, y: 4), control1: .init(x: 21, y: 4), control2: .init(x: 44, y: -6))
                heart.addCurve(to: .init(x: 50, y: 22), control1: .init(x: 56, y: -6), control2: .init(x: 79, y: 4))
                layer(0, 7 * (1 - beat), scale: beat) { fill(heart, 0xFF83A4) }
            } else if pose.cue == .star {
                star(16 + 70 * beat, 21 - 12 * beat, 12, 0xFFE397)
            } else if pose.cue == .taskCompleted || pose.cue == .encore {
                star(11, 17, 9 * beat, 0xFFF0A5)
                star(90, 74, 8 * beat, 0xC2FFEC)
            }
        }
    }

    private func crab() {
        for x: CGFloat in [23, 37, 53.5, 67.5] { box(x, 61, 9.5, 21, 4.75, tint) }
        for x: CGFloat in [3, 72] { box(x, 39, 25, 17, 6, tint) }
        box(16, 19, 68, 50, 11.5, tint)
        for x: CGFloat in [30, 62] {
            box(x, 34, 8, 12, 3.2, 0x251F32)
            if large { oval(x+3, 37, 1.2, 1.2, 0xFFFFFF) }
        }
        if large {
            oval(28, 25, 5, 2, 0xFFFFFF, alpha: 0.65)
            for x: CGFloat in [28, 72] { oval(x, 51, 5, 2.6, 0xFF887C, alpha: 0.6) }
        }
    }

    private func cat() {
        let white: UInt32 = 0xE9F2FF
        let twitch = max(0, cos(2 * time - 2))
        layer(angle: 3 * energy * sin(4 * time) + encore * 12) {
            for side: CGFloat in [-1, 1] {
                let x = 50 + side * 29
                layer(angle: side * (pow(twitch, 14) * 24 * energy + 28 * encore), pivot: .init(x: x, y: 29)) {
                    let ear = CGMutablePath()
                    ear.move(to: .init(x: x + side * 9, y: 38))
                    ear.addQuadCurve(to: .init(x: x - side * 3, y: 11), control: .init(x: x + side * 11, y: 1))
                    ear.addLine(to: .init(x: x - side * 20, y: 26))
                    fill(ear, white)
                    oval(x, 23, 4, 6, tint)
                }
                box(side < 0 ? 3 : 81, 41, 16, 26, 7, tint)
            }
            box(10, 21, 80, 62, 28, white)
            box(17, 33, 66, 42, 19, 0x182536)
            if large { oval(29, 40, 5, 2.2, 0xFFFFFF, alpha: 0.55) }
            layer(energy * 4 * tanh(3 * sin(time)), 0) {
                eye(37, 53, visor: true)
                eye(63, 53, visor: true)
                if large {
                    line([.init(x: 45, y: 58), .init(x: 48, y: 60), .init(x: 50, y: 58),
                          .init(x: 52, y: 60), .init(x: 55, y: 58)], tint, width: 2)
                }
            }
        }
    }

    private func whale() {
        let swing = energy * sin(4 * time) + encore
        layer(angle: 6 * energy * cos(2 * time)) {
            layer(angle: 24 * swing, pivot: .init(x: 73, y: 54)) {
                let tail = CGMutablePath()
                tail.move(to: .init(x: 69, y: 52))
                tail.addCurve(to: .init(x: 91, y: 50), control1: .init(x: 94, y: 12), control2: .init(x: 107, y: 34))
                tail.addCurve(to: .init(x: 68, y: 58), control1: .init(x: 111, y: 72), control2: .init(x: 88, y: 75))
                fill(tail, tint)
            }
            box(3, 23, 79, 60, 30, tint)
            let belly = CGMutablePath()
            belly.move(to: .init(x: 5, y: 64))
            belly.addCurve(to: .init(x: 80, y: 64), control1: .init(x: 31, y: 59), control2: .init(x: 56, y: 74))
            belly.addCurve(to: .init(x: 5, y: 64), control1: .init(x: 71, y: 90), control2: .init(x: 17, y: 90))
            fill(belly, 0xEDF7FF)
            layer(angle: -35 + 26 * swing, pivot: .init(x: 49, y: 57)) {
                box(47, 55, 10, 19, 5, tint)
            }
            eye(22, 51)
            if large {
                oval(29, 58, 5, 2.6, 0xFF887C, alpha: 0.7)
                oval(26, 31, 6, 2.6, 0xFFFFFF, alpha: 0.65)
            }
            let spray = min(1, pow(max(0, cos(2 * time)), 6) * energy + encore)
            for side: CGFloat in [-1, 1] {
                let x = 41 + side * (5 + 4 * spray)
                layer(angle: side * 45, pivot: .init(x: x, y: 16)) {
                    box(x-3, 10, 6, 12, 3, tint)
                }
                oval(41 + side * (7 + 11 * spray), 12 - 11 * spray, 3 * spray, 3 * spray, tint)
            }
        }
    }

    private func star(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ value: UInt32) {
        let path = CGMutablePath()
        path.move(to: .init(x: x - radius * 0.14, y: y - radius * 0.85))
        for turn in 0..<4 {
            let angle = CGFloat(turn) * .pi / 2
            func point(_ a: CGFloat, _ b: CGFloat) -> CGPoint {
                CGPoint(x: x + radius * (a * cos(angle) - b * sin(angle)),
                        y: y + radius * (a * sin(angle) + b * cos(angle)))
            }
            path.addQuadCurve(to: point(0.14, -0.85), control: point(0, -1.13))
            path.addLine(to: point(0.33, -0.47))
            path.addQuadCurve(to: point(0.47, -0.33), control: point(0.38, -0.38))
            path.addLine(to: point(0.85, -0.14))
        }
        fill(path, value)
    }

    private func twins() {
        let orbit = time - 0.78 + encore * .pi
        let depth = sin(orbit)
        func satellite() {
            // Center the orbit on the canvas and leave room for the rotating tips,
            // including the outer layer's tap scale, tilt and error shake.
            let x = 50 + 39 * cos(orbit)
            let y = 51 + 31 * depth - 7 * cos(orbit)
            layer(angle: 180 * time / .pi, pivot: .init(x: x, y: y)) {
                star(x, y, 10 + 1.5 * depth, 0xD1C2FF)
            }
        }
        if depth <= 0 { satellite() }
        layer(angle: -energy * 10 * sin(time) + encore * 90, pivot: CGPoint(x: 46, y: 51)) {
            star(46, 51, 44, tint)
            if large {
                oval(38, 27, 3, 5, 0xFFFFFF, alpha: 0.65)
                for x: CGFloat in [28, 64] { oval(x, 58, 5, 2.6, 0xFF887C, alpha: 0.65) }
            }
            eye(35, 51)
            eye(57, 51)
        }
        if depth > 0 { satellite() }
    }

    private func terminal() {
        box(5, 15, 90, 70, 17, tint)
        box(11, 28, 78, 51, 11, 0x172538)
        for x: CGFloat in [20, 29, 38] { oval(x, 22, 2.5, 2.5, 0xFFFFFF) }
        layer(4 * energy * sin(time) + 9 * encore, 0) {
            line([.init(x: 25, y: 41), .init(x: 38, y: 52), .init(x: 25, y: 63)], tint, width: 6)
            if cos(4 * time) >= -0.5 || encore > 0 { box(47, 60, 21, 6, 3, tint) }
        }
        if encore > 0 { star(77, 43, 9 * encore, 0xFFF0A5) }
    }

    private func envelope() {
        for s: CGFloat in [-1, 1] {
            let x = 50 + s * 33
            layer(angle: s * (-28 + 20 * energy * sin(4 * time) - 50 * encore), pivot: .init(x: x, y: 54)) {
                box(x - (s < 0 ? 18 : 0), 45, 18, 13, 6, 0xF7F9FF)
            }
        }
        box(15, 24, 70, 54, 11, tint)
        line([.init(x: 20, y: 30), .init(x: 50, y: 47), .init(x: 80, y: 30)], 0xFFFFFF)
        eye(37, 58)
        eye(63, 58)
    }
}
