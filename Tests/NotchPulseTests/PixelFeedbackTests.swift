import AVFoundation
import XCTest
@testable import NotchPulse

final class PixelFeedbackTests: XCTestCase {
    func testEveryCharacterHasFiveDistinctPosesAndNoEmptyAnimationFrames() throws {
        var poses = Set<[UInt32]>()
        for companion in Companion.allCases {
            for activity: SessionActivityState in [.running, .waitingApproval, .completed, .error, .idle] {
                for frame in 0..<48 {
                    let pixels = CompanionArt(companion, state: activity, frame: frame).pixels
                    XCTAssertEqual(pixels.count, 22 * 22)
                    XCTAssertGreaterThan(pixels.filter { $0 != 0 }.count, 12)
                    if frame == 19 { XCTAssertTrue(poses.insert(pixels).inserted) }
                }
                let image = try XCTUnwrap(PixelSprite.image(for: companion, pose: .init(activity: activity)))
                XCTAssertEqual(image.width, 22)
                XCTAssertEqual(image.height, 22)
                XCTAssertFalse(image.shouldInterpolate)
            }
        }
        XCTAssertEqual(poses.count, 20)
    }

    func testThreeSurprisesHaveDistinctKeyPosesForEveryCompanion() {
        var poses = Set<[UInt32]>()
        for companion in Companion.allCases {
            for cue: PixelCue in [.heart, .star, .encore] {
                let pose = CompanionPose.reaction(cue, phase: .accent, companion: companion)
                XCTAssertEqual(pose.effect, cue)
                let art = CompanionArt(companion, state: pose.activity, frame: pose.frame, effect: pose.effect)
                XCTAssertTrue(poses.insert(art.pixels).inserted)
                XCTAssertNotEqual(art.pixels, CompanionArt(companion, state: pose.activity, frame: pose.frame).pixels)
            }
        }
    }

    @MainActor
    func testCompanionSelectionPersistsAndLeavesExistingSettingsAlone() {
        let suite = "NotchPulseTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("街机", forKey: "np.soundTheme")
        defaults.set(false, forKey: "np.soundEnabled")
        defaults.set(0.67, forKey: "np.soundVolume")
        defaults.set(true, forKey: "np.syncCodexQuota")
        defaults.set(true, forKey: "np.syncDeepSeekQuota")
        let state = AppState(defaults: defaults)
        XCTAssertEqual(state.companion, .onigiri)
        XCTAssertNil(defaults.object(forKey: "np.companion"))
        for companion in Companion.allCases {
            state.companion = companion
            XCTAssertEqual(SoundService.shared.companion, companion)
            let restored = AppState(defaults: defaults)
            XCTAssertEqual(restored.companion, companion)
            XCTAssertEqual(restored.soundTheme, .retroArcade)
            XCTAssertFalse(restored.soundEnabled)
            XCTAssertEqual(restored.soundVolume, 0.67, accuracy: 0.001)
            XCTAssertTrue(restored.syncCodexQuota && restored.syncDeepSeekQuota)
        }
        defaults.set("missing", forKey: "np.companion")
        XCTAssertEqual(AppState(defaults: defaults).companion, .onigiri)
    }

    func testAccentsAndReducedMotionSettleAtSameDeadline() {
        for cue: PixelCue in [.click, .taskCompleted, .approval, .heart, .star, .encore, .failure] {
            let reaction = PixelReaction(cue)
            let dates = reaction.dates(reduced: false)
            XCTAssertEqual(dates.count, PixelReaction.Phase.allCases.count)
            XCTAssertEqual(dates.sorted(), dates)
            XCTAssertEqual(reaction.dates(reduced: true), [reaction.start, dates.last!])
            for (date, phase) in zip(dates, PixelReaction.Phase.allCases) {
                XCTAssertEqual(reaction.phase(at: date, reduced: false), phase)
                XCTAssertEqual(reaction.phase(at: date, reduced: true), phase == .rest ? .rest : .accent)
            }
            XCTAssertEqual(reaction.phase(at: reaction.start.addingTimeInterval(cue.accent), reduced: false), .accent)
            XCTAssertEqual(reaction.phase(at: reaction.start.addingTimeInterval(1), reduced: false), .rest)
        }
    }

    func testMuteAlwaysWinsAndAlertsOnlyDoesNotSilenceExplicitPreviews() {
        for cue in PixelCue.allCases {
            for preview in [false, true] {
                for quiet in [false, true] {
                    XCTAssertFalse(cue.isAudible(enabled: false, alertsOnly: quiet, preview: preview))
                    let important = cue == .taskCompleted || cue == .approval
                    XCTAssertEqual(cue.isAudible(enabled: true, alertsOnly: quiet, preview: preview),
                                   preview || !quiet || important)
                }
            }
        }
    }

    func testSynthesizedSoundsAreShortDecodableAndBounded() throws {
        for arcade in [false, true] {
            for companion in Companion.allCases {
                try checkSounds(companion: companion, arcade: arcade)
            }
        }
    }

    func testCompanionCuesDoNotReuseAnotherCharactersSound() {
        for arcade in [false, true] {
            for cue: PixelCue in [.click, .encore, .failure, .heart, .star, .taskCompleted, .approval] {
                let bank = Companion.allCases.map {
                    SoundService.shared.synthesizedWav(cue, companion: $0, arcade: arcade)
                }
                XCTAssertEqual(Set(bank).count, Companion.allCases.count)
            }
        }
    }

    private func checkSounds(companion: Companion, arcade: Bool) throws {
        var sounds = Set<Data>()
        for cue in PixelCue.allCases {
            let data = SoundService.shared.synthesizedWav(cue, companion: companion, arcade: arcade)
            let player = try AVAudioPlayer(data: data)
            XCTAssertGreaterThan(player.duration, 0.05)
            XCTAssertLessThan(player.duration, 0.75)
            XCTAssertEqual(player.numberOfChannels, 1)
            let pcm = Array(data.dropFirst(44))
            XCTAssertEqual(pcm.count % 2, 0)
            var peak = 0
            for i in stride(from: 0, to: pcm.count, by: 2) {
                let sample = Int16(bitPattern: UInt16(pcm[i]) | UInt16(pcm[i+1]) << 8)
                peak = max(peak, abs(Int(sample)))
            }
            XCTAssertGreaterThan(peak, 1_000, "\(cue)")
            XCTAssertLessThan(peak, 16_384, "\(cue)")
            XCTAssertTrue(pcm.suffix(64).allSatisfy { $0 == 0 })
            XCTAssertTrue(sounds.insert(data).inserted)
        }
    }

    @MainActor
    func testRealEventsTargetOnlyTheirSessionEvenWithSoundAndPeekOff() throws {
        let state = makeState()
        state.autoPeekOnEvents = false
        state.onRequestAutoExpand = { _ in XCTFail("unexpected expansion") }
        let session = AgentSession(id: "first", title: "Example", source: .webhook, promptPreview: "",
                                   currentAction: "", tasks: [], state: .completed, startedAt: .now,
                                   updatedAt: .now, jumpTargetApp: "iTerm2")
        state.notifySessionEvent(session: session, kind: .completed)
        XCTAssertEqual(state.reaction(for: .completed, sessionID: "first")?.cue, .taskCompleted)
        XCTAssertNil(state.reaction(for: .completed, sessionID: "second"))
        XCTAssertNil(state.reaction(for: .running))
        let request = PendingApproval(sessionId: "second", title: "Review", detail: "example")
        state.enqueueApproval(request)
        let wave = try XCTUnwrap(state.reaction(for: .waitingApproval, sessionID: "second"))
        state.notifySessionEvent(session: session, kind: .completed)
        XCTAssertEqual(state.lastReaction, wave)
        XCTAssertEqual(state.activeApproval, request)
        XCTAssertNil(state.activePeekEvent)
        XCTAssertFalse(state.isExpanded)
    }

    @MainActor
    func testPreferenceMigrationKeepsExplicitThemesAndQuietMode() {
        let suite = "NotchPulseTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: "np.soundEnabled")
        let state = AppState(defaults: defaults)
        XCTAssertEqual(state.soundTheme, .crystal)
        XCTAssertFalse(state.alertsOnly)
        state.alertsOnly = true
        for theme in SoundTheme.allCases {
            state.soundTheme = theme
            let restored = AppState(defaults: defaults)
            XCTAssertEqual(restored.soundTheme, theme)
            XCTAssertTrue(restored.alertsOnly)
            XCTAssertFalse(restored.soundEnabled)
        }
    }
}
