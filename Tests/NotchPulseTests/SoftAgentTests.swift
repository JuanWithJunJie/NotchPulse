import XCTest
import AVFoundation
@testable import NotchPulse

final class SoftAgentTests: XCTestCase {
    private let states: [SessionActivityState] = [.running, .waitingApproval, .completed, .error, .idle]

    func testOnlyLiveInteractionsUseFasterFrames() throws {
        let start = Date(timeIntervalSinceReferenceDate: 48)
        for state in states {
            let base = SoftPose(source: .antigravity, activity: state)
            for cue in [PixelCue.click, .heart, .star, .encore, .approval] {
                let reaction = PixelReaction(cue, start: start)
                func pose(_ offset: Double) -> SoftPose {
                    base.at(start.addingTimeInterval(offset), phase: 17, reaction: reaction, reduced: false)
                }
                let expected = cue == .approval ? 0.05 : 1.0 / 30
                XCTAssertEqual(try XCTUnwrap(pose(0.05).interval), expected, accuracy: 0.00001)
                XCTAssertEqual(pose(1).interval, base.interval)
                XCTAssertEqual(pose(1), base.at(start.addingTimeInterval(1), phase: 17, reaction: nil, reduced: false))
            }
        }
        XCTAssertEqual(SoftPose(source: .codex, activity: .running).interval, 0.05)
        XCTAssertNil(SoftPose(source: .claudeCode, activity: .running, cue: .heart).interval)
    }

    func testAgentSilhouettesAndStateColorsAreDistinctAtBothSizes() throws {
        XCTAssertEqual(states.map(\.softColor), [0x69B7FF, 0xFFB85D, 0x6FDDA9, 0xFF8387, 0x98A4BA])
        for large in [false, true] {
            var images = Set<Data>()
            for source in AgentSource.allCases {
                for activity in states {
                    let frame = try XCTUnwrap(SoftArt.image(.init(source: source, activity: activity), large: large))
                    XCTAssertEqual(frame.width, large ? 160 : 64)
                    let data = try XCTUnwrap(frame.dataProvider?.data) as Data
                    XCTAssertTrue(images.insert(data).inserted)
                    let bytes = [UInt8](data)
                    let tint = activity.softColor
                    let rgb = [16, 8, 0].map { Int((tint >> $0) & 255) }
                    let matching = stride(from: 0, to: bytes.count, by: 4).filter { i in
                        bytes[i+3] == 255 && (0..<3).allSatisfy { abs(Int(bytes[i+$0]) - rgb[$0]) < 25 }
                    }
                    XCTAssertGreaterThan(matching.count, 12, "\(source) \(activity)")
                }
            }
        }
    }

    func testMotionAndSurprisesAreSessionLocalAndNeverOverrideColor() throws {
        let now = Date(timeIntervalSinceReferenceDate: 135)
        for source in AgentSource.allCases {
            let base = SoftPose(source: source, activity: .running)
            let still = base.at(now, phase: 11, reaction: nil, reduced: true)
            XCTAssertEqual(still, base)
            let live = base.at(now, phase: 11, reaction: nil, reduced: false)
            if source == .claudeCode {
                XCTAssertEqual(live, base)
                XCTAssertNil(base.interval)
                continue
            }
            XCTAssertNotEqual(still, live)
            XCTAssertNotEqual(live, base.at(now, phase: 2, reaction: nil, reduced: false))
            XCTAssertEqual(live, base.at(now.addingTimeInterval(4), phase: 11, reaction: nil, reduced: false))
            var variants = Set<Data>()
            for cue: PixelCue in [.heart, .star, .encore] {
                let reaction = PixelReaction(cue, start: now)
                let accent = base.at(now.addingTimeInterval(cue.accent), phase: 0, reaction: reaction, reduced: true)
                XCTAssertEqual(accent.accent, 10)
                XCTAssertEqual(accent.activity, .running)
                let image = try XCTUnwrap(SoftArt.image(accent, large: true))
                XCTAssertTrue(variants.insert(try XCTUnwrap(image.dataProvider?.data) as Data).inserted)
                XCTAssertEqual(base.at(now.addingTimeInterval(1), phase: 0, reaction: reaction, reduced: true), base)
            }
            for frame in [0, 11, 33] {
                let pose = SoftPose(source: source, activity: .running, frame: frame)
                let image = try XCTUnwrap(SoftArt.image(pose, large: false))
                XCTAssertTrue(variants.insert(try XCTUnwrap(image.dataProvider?.data) as Data).inserted)
            }
        }
    }

    func testTwinStarsStayInsideCanvasThroughoutOrbit() throws {
        let cases: [(SessionActivityState, PixelCue?)] = [
            (.running, nil), (.running, .click), (.running, .encore),
            (.waitingApproval, .approval), (.error, .failure)
        ]
        for large in [false, true] {
            for (activity, cue) in cases {
                for frame in 0..<80 {
                    let pose = SoftPose(source: .antigravity, activity: activity, frame: frame,
                                        cue: cue, accent: cue == nil ? 0 : 10)
                    let image = try XCTUnwrap(SoftArt.image(pose, large: large))
                    let data = try XCTUnwrap(image.dataProvider?.data) as Data
                    let last = image.width - 1
                    func hasInk(_ x: Int, _ y: Int) -> Bool {
                        data[y * image.bytesPerRow + x * 4 + 3] > 0
                    }
                    if (0...last).contains(where: { i in
                        hasInk(0, i) || hasInk(last, i) || hasInk(i, 0) || hasInk(i, last)
                    }) {
                        XCTFail("Artwork touches the \(image.width) px canvas edge at \(pose)")
                        break
                    }
                }
            }
        }
    }

    func testSoftCuesAreShortAndDistinctPerAgent() throws {
        for arcade in [false, true] {
            for cue: PixelCue in [.click, .approval, .taskCompleted, .failure, .allow, .deny, .stepDone, .heart, .star, .encore] {
                var bank = Set<Data>()
                for source in AgentSource.allCases {
                    let sound = SoundService.shared.synthesizedWav(cue, companion: .octopus, arcade: arcade, agent: source)
                    XCTAssertTrue(bank.insert(sound).inserted, "\(source) \(cue)")
                    let audio = try AVAudioPlayer(data: sound)
                    XCTAssertTrue((0.05...0.75).contains(audio.duration))
                    XCTAssertTrue(sound.suffix(64).allSatisfy { $0 == 0 })
                }
            }
        }
    }

    @MainActor func testOptOutKeepsOriginalPreferencesAndIslandFollowsPriority() {
        let suite = "NotchPulseTests.\(UUID().uuidString)"
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        prefs.set("octopus", forKey: "np.companion")
        prefs.set("街机", forKey: "np.soundTheme")
        prefs.set(false, forKey: "np.soundEnabled")
        prefs.set(true, forKey: "np.syncDeepSeekQuota")
        prefs.set(true, forKey: "np.syncCodexQuota")
        let before = prefs.persistentDomain(forName: suite)! as NSDictionary
        let state = AppState(defaults: prefs)
        XCTAssertTrue(state.softAgents)
        XCTAssertEqual(before, prefs.persistentDomain(forName: suite)! as NSDictionary)
        let cat = AgentSession(id: "1", title: "cat", source: .codex, promptPreview: "", currentAction: "",
                               tasks: [], state: .running, startedAt: .now, updatedAt: .now, jumpTargetApp: "")
        var whale = cat
        whale.id = "2"
        whale.source = .deepseekHarness
        whale.state = .waitingApproval
        state.updateCodexLocalSessions([cat])
        state.updateDeepSeekSessions([whale])
        XCTAssertEqual(state.islandSession?.source, .deepseekHarness)
        state.updateDeepSeekSessions([])
        XCTAssertEqual(state.islandSession?.source, .codex)
        state.softAgents = false
        let restored = AppState(defaults: prefs)
        XCTAssertFalse(restored.softAgents)
        XCTAssertEqual(restored.companion, .octopus)
        XCTAssertEqual(restored.soundTheme, .retroArcade)
        XCTAssertTrue(restored.syncCodexQuota && restored.syncDeepSeekQuota)
    }
}
