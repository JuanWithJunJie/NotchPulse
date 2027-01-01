import XCTest
@testable import NotchPulse

final class SessionCompanionTests: XCTestCase {
    private let activities: [SessionActivityState] = [.running, .waitingApproval, .completed, .error, .idle]

    func testEveryAgentKeepsItsOwnColoursAcrossCharactersAndStates() {
        let sources = AgentSource.allCases
        XCTAssertEqual(Set(sources.map { $0.companionPalette.body }).count, sources.count)
        for companion in Companion.allCases {
            for state in activities {
                for frame in [0, 10, 19, 42] {
                    var variants = Set<[UInt32]>()
                    let original = CompanionArt(companion, state: state, frame: frame)
                    for source in sources {
                        let art = CompanionArt(companion, state: state, frame: frame, source: source)
                        let palette = source.companionPalette
                        let body = (palette.body << 8 | 0xFF).bigEndian
                        let light = (palette.light << 8 | 0xFF).bigEndian
                        XCTAssertTrue(art.pixels.contains(body) || art.pixels.contains(light))
                        XCTAssertEqual(art.pixels.map { $0 == 0 }, original.pixels.map { $0 == 0 })
                        XCTAssertTrue(variants.insert(art.pixels).inserted)
                    }
                }
            }
        }
    }

    func testFrameCacheSeparatesSourcesAndNeutralPreviewsIncludingReactions() throws {
        let sources: [AgentSource?] = AgentSource.allCases.map { $0 } + [nil]
        for companion in Companion.allCases {
            for cue: PixelCue in [.click, .approval, .taskCompleted, .failure] {
                let pose = CompanionPose.reaction(cue, phase: .accent, companion: companion)
                var variants = Set<Data>()
                for source in sources {
                    let image = try XCTUnwrap(PixelSprite.image(for: companion, pose: pose, source: source))
                    let data = try XCTUnwrap(image.dataProvider?.data) as Data
                    XCTAssertTrue(variants.insert(data).inserted)
                }
            }
        }
    }

    func testEveryRowMovesWithoutInteractionAndRestingRowsDoNotCelebrateAgain() {
        let motion = SessionCompanionMotion(sessionID: "build", source: .codex)
        for state in activities {
            let poses = (0..<48).map { motion.pose(for: state, tick: $0) }
            XCTAssertTrue(poses.allSatisfy { $0.effect == nil })
            if state == .completed || state == .idle {
                XCTAssertEqual(Set(poses.map(\.lift)), [0, 1])
                if state == .completed { XCTAssertEqual(Set(poses.map(\.frame)), [19]) }
            } else {
                for companion in Companion.allCases {
                    let frames = poses.map {
                        CompanionArt(companion, state: state, frame: $0.frame, source: motion.source).pixels
                    }
                    XCTAssertGreaterThan(Set(frames).count, 1)
                }
            }
        }
        let active = SessionCompanionMotion.interval(for: .running, calm: false, fastTyping: false)
        let quiet = SessionCompanionMotion.interval(for: .completed, calm: true, fastTyping: false)
        XCTAssertGreaterThan(quiet, active)
    }

    func testPhaseFollowsSessionIdentityAcrossReordering() {
        func pose(_ id: String) -> CompanionPose {
            SessionCompanionMotion(sessionID: id, source: .codex).pose(for: .running, tick: 456)
        }
        XCTAssertNotEqual(pose("first"), pose("second"))
        let initial = ["first", "second"].map(pose)
        let reordered = ["second", "first"].map(pose)
        XCTAssertEqual(reordered, initial.reversed())
        XCTAssertEqual(pose("first"), SessionCompanionMotion(sessionID: "first", source: .codex)
            .pose(for: .running, tick: 456 + 48))
    }
}
