import SwiftUI

/// Only the illustration ticks. Static artwork and Reduce Motion use no ambient timer.
struct SoftMascotView: View {
    let source: AgentSource
    let activity: SessionActivityState
    let size: CGFloat
    var sessionID: String = ""
    var reaction: PixelReaction?
    var still = false

    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var activeReaction: PixelReaction?

    private var base: SoftPose { SoftPose(source: source, activity: activity) }
    private var phase: Int { sessionID.utf8.reduce(0) { ($0 * 31 + Int($1)) % 80 } }

    var body: some View {
        Group {
            if still || base.interval == nil {
                image(base)
            } else if reduced {
                image(base.at(.now, phase: phase, reaction: activeReaction, reduced: true))
            } else {
                AnimatedSprite(base: base, phase: phase, large: size > 32, reaction: activeReaction)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: reaction) {
            guard !Task.isCancelled else { return }
            guard let reaction, let end = reaction.dates(reduced: reduced).last, end > .now else {
                activeReaction = nil
                return
            }
            activeReaction = reaction
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            if !Task.isCancelled { activeReaction = nil }
        }
    }

    @ViewBuilder private func image(_ pose: SoftPose) -> some View {
        if let frame = SoftArt.image(pose, large: size > 32) {
            Image(decorative: frame, scale: 1)
                .resizable()
                .interpolation(.high)
                .transaction { $0.animation = nil }
        }
    }
}

/// A frame invalidates only this layer, leaving the SwiftUI row and drawer layout alone.
private struct AnimatedSprite: NSViewRepresentable, Equatable {
    let base: SoftPose
    let phase: Int
    let large: Bool
    let reaction: PixelReaction?

    func makeNSView(context: Context) -> SpriteView {
        let view = SpriteView()
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: SpriteView, context: Context) { view.sprite = self }
    static func dismantleNSView(_ view: SpriteView, coordinator: ()) { view.sprite = nil }

    final class SpriteView: NSView {
        var sprite: AnimatedSprite? {
            didSet { if oldValue != sprite { refresh() } }
        }
        private var timer: Timer?
        private var frameImage: CGImage?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            let center = NotificationCenter.default
            let change = NSWindow.didChangeOcclusionStateNotification
            center.removeObserver(self, name: change, object: window)
            if let newWindow {
                center.addObserver(self, selector: #selector(visibilityChanged(_:)), name: change, object: newWindow)
            }
        }

        @objc private func visibilityChanged(_ notification: Notification) { refresh() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            refresh()
        }

        override func viewDidHide() {
            super.viewDidHide()
            stop()
        }

        override func viewDidUnhide() {
            super.viewDidUnhide()
            refresh()
        }

        private func stop() {
            timer?.invalidate()
            timer = nil
        }

        private func refresh() {
            guard let sprite, window?.occlusionState.contains(.visible) == true, !isHiddenOrHasHiddenAncestor else {
                stop()
                return
            }
            let pose = sprite.base.at(.now, phase: sprite.phase, reaction: sprite.reaction, reduced: false)
            frameImage = SoftArt.image(pose, large: sprite.large)
            needsDisplay = true

            guard let step = pose.interval, timer?.timeInterval != step else { return }
            stop()
            // Align wakeups across rows while retaining each session's own pose offset.
            let next = (floor(Date.timeIntervalSinceReferenceDate / step) + 1) * step
            let clock = Timer(fire: Date(timeIntervalSinceReferenceDate: next),
                              interval: step, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            timer = clock
            RunLoop.main.add(clock, forMode: .common)
        }

        override func draw(_ dirtyRect: NSRect) {
            guard let frameImage, let context = NSGraphicsContext.current?.cgContext else { return }
            context.interpolationQuality = .high
            context.draw(frameImage, in: bounds)
        }

        deinit { timer?.invalidate() }
    }
}
