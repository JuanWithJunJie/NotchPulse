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

    @ViewBuilder var body: some View {
        if let interval = base.interval, !still {
            // Keep one clock alive. A nested clock stops when its outer timeline ends.
            Group {
                if reduced {
                    image(pose(at: .now))
                } else {
                    TimelineView(.animation(minimumInterval: activeReaction == nil ? interval : 0.05)) { tick in
                        image(pose(at: tick.date))
                    }
                }
            }
            .task(id: reaction) {
                // Return slow states to their normal cadence even if the parent keeps the cue.
                guard !Task.isCancelled else { return }
                guard let reaction, let end = reaction.dates(reduced: reduced).last, end > .now else {
                    activeReaction = nil
                    return
                }
                activeReaction = reaction
                try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
                if !Task.isCancelled { activeReaction = nil }
            }
        } else {
            image(base)
        }
    }

    private func pose(at date: Date) -> SoftPose {
        let phase = sessionID.utf8.reduce(0) { ($0 * 31 + Int($1)) % 80 }
        return base.at(date, phase: phase, reaction: activeReaction, reduced: reduced)
    }

    @ViewBuilder private func image(_ pose: SoftPose) -> some View {
        if let frame = SoftArt.image(pose, large: size > 32) {
            Image(decorative: frame, scale: 1)
                .resizable()
                .interpolation(.high)
                .frame(width: size, height: size)
                .transaction { $0.animation = nil }
                .accessibilityHidden(true)
        }
    }
}
