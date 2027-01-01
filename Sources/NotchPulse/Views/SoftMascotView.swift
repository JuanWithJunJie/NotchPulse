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

    private var base: SoftPose { SoftPose(source: source, activity: activity) }

    @ViewBuilder var body: some View {
        if still || base.interval == nil {
            image(base)
        } else if let reaction, reaction.phase(at: .now, reduced: reduced) != .rest {
            let dates = reaction.dates(reduced: reduced)
            let end = dates.last?.timeIntervalSince(reaction.start) ?? 0
            let steps = reduced ? [] : stride(from: 0.05, to: end, by: 0.05).map(reaction.start.addingTimeInterval)
            TimelineView(.explicit(Set(dates + steps).sorted())) { tick in
                if reaction.phase(at: tick.date, reduced: reduced) == .rest {
                    ambient
                } else {
                    image(pose(at: tick.date, reaction: reaction))
                }
            }
            .id(reaction.start)
        } else {
            ambient
        }
    }

    @ViewBuilder private var ambient: some View {
        if let interval = base.interval, !reduced {
            TimelineView(.animation(minimumInterval: interval)) { tick in
                image(pose(at: tick.date, reaction: nil))
            }
        } else {
            image(base)
        }
    }

    private func pose(at date: Date, reaction: PixelReaction?) -> SoftPose {
        let phase = sessionID.utf8.reduce(0) { ($0 * 31 + Int($1)) % 80 }
        return base.at(date, phase: phase, reaction: reaction, reduced: reduced)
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
