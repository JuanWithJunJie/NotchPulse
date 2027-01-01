import AppKit
import SwiftUI
import XCTest
@testable import NotchPulse

/// Control visibility even if the desktop running the tests is covered.
private final class MotionPanel: NSPanel {
    var covered = false {
        didSet { NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: self) }
    }
    override var occlusionState: NSWindow.OcclusionState { covered ? [] : .visible }
}

@MainActor
private final class LayoutCounter<Content: View>: NSHostingView<Content> {
    var passes = 0

    override func layout() {
        passes += 1
        super.layout()
    }
}

@MainActor
final class RenderSmokeTests: XCTestCase {
    func testFourRunningSpritesDoNotContinuouslyRelayoutTheHost() async throws {
        let sources: [AgentSource] = [.codex, .deepseekHarness, .antigravity, .webhook]
        let host = LayoutCounter(rootView: VStack {
            ForEach(sources, id: \.self) { source in
                SoftMascotView(source: source, activity: .running, size: 20, sessionID: source.rawValue)
            }
        })
        let panel = try show(host, size: NSSize(width: 50, height: 120))
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(400))
        host.passes = 0
        try await Task.sleep(for: .milliseconds(650))
        // Allow incidental window updates, but not one layout per animation frame.
        XCTAssertLessThan(host.passes, 5)
    }

    func testRunningWaveformUsesThreeIndependentLayerAnimations() async throws {
        func pulses(_ layer: CALayer) -> [CABasicAnimation] {
            let animations = (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) as? CABasicAnimation }
            return animations.filter { $0.keyPath == "transform.scale.y" } +
                (layer.sublayers ?? []).flatMap { pulses($0) }
        }
        let host = NSHostingView(rootView: MiniPulseWaveform(color: .blue))
        host.wantsLayer = true
        let panel = try show(host, size: NSSize(width: 32, height: 32))
        defer { panel.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(150))
        let bars = pulses(try XCTUnwrap(host.layer))
        XCTAssertEqual(bars.count, 3)
        XCTAssertTrue(bars.allSatisfy { $0.autoreverses && $0.repeatCount.isInfinite })
    }

    private func show(_ host: NSView, size: NSSize) throws -> MotionPanel {
        _ = NSApplication.shared
        try XCTSkipIf(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || NSScreen.main == nil,
                      "Ambient motion requires an active display with motion enabled")
        let panel = MotionPanel(contentRect: NSRect(origin: .zero, size: size),
                                styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0.02
        panel.contentView = host
        panel.orderFrontRegardless()
        return panel
    }

    func testAmbientMotionResumesAfterReactionWithoutParentUpdates() async throws {
        try await checkAmbientMotion(size: 66, sessionID: "")
    }

    func testSessionMotionResumesAfterReactionWithoutParentUpdates() async throws {
        try await checkAmbientMotion(size: 20, sessionID: "running-session")
    }

    func testCollapsedSpritePausesWhenCoveredAndResumesWhenVisible() async throws {
        let host = NSHostingView(rootView: SoftMascotView(source: .codex, activity: .running,
                                                         size: 22, sessionID: "collapsed"))
        let panel = try show(host, size: NSSize(width: 22, height: 22))
        defer { panel.orderOut(nil) }
        for covered in [true, false] {
            panel.covered = covered
            try await Task.sleep(for: .milliseconds(150))
            var images = Set<Data>()
            for _ in 0..<5 {
                try await Task.sleep(for: .milliseconds(110))
                images.insert(try snapshot(host))
            }
            XCTAssertEqual(images.count == 1, covered)
        }
    }

    private func snapshot(_ host: NSView) throws -> Data {
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    private func checkAmbientMotion(size: CGFloat, sessionID: String) async throws {
        let bounds = NSRect(x: 0, y: 0, width: size, height: size)
        let sprite = SoftMascotView(source: .codex, activity: .running, size: size, sessionID: sessionID)
        let host = NSHostingView(rootView: sprite)
        let panel = try show(host, size: bounds.size)
        defer { panel.orderOut(nil) }

        // A working pose model alone cannot detect a stalled display.
        for cue: PixelCue in [.click, .encore] {
            let reaction = PixelReaction(cue)
            host.rootView = SoftMascotView(source: .codex, activity: .running, size: size,
                                           sessionID: sessionID, reaction: reaction)
            let end = try XCTUnwrap(reaction.dates(reduced: false).last)
            try await Task.sleep(for: .seconds(end.timeIntervalSinceNow + 0.2))
            var frames = Set<Data>()
            for _ in 0..<5 {
                try await Task.sleep(for: .milliseconds(120))
                frames.insert(try snapshot(host))
            }
            XCTAssertGreaterThan(frames.count, 1, "Ambient motion stopped after \(cue)")
        }
    }

    func testApprovalBannerFitsShortCommandsAndBoundsLongOnes() {
        _ = NSApplication.shared
        let state = makeState()
        func height(lines: Int) -> CGFloat {
            let command = (1...lines).map { "echo line \($0)" }.joined(separator: "\n")
            let request = PendingApproval(sessionId: "build", title: "Review", detail: command, toolName: "Bash")
            let view = ApprovalBannerView(approval: request).environmentObject(state).frame(width: 480)
            return NSHostingView(rootView: view).fittingSize.height
        }
        let short = height(lines: 2)
        let long = height(lines: 40)
        XCTAssertGreaterThan(short, 60)
        XCTAssertGreaterThan(long, short)
        XCTAssertLessThan(long, 250)
    }

    func testCompanionSettingsFitTheNarrowDrawer() throws {
        _ = NSApplication.shared
        let state = makeState()
        for companion in Companion.allCases {
            state.companion = companion
            let content = CompanionSettingsView()
                .environmentObject(state)
                .environment(\.colorScheme, .dark)
            let fit = NSHostingView(rootView: content).fittingSize
            XCTAssertLessThanOrEqual(fit.width, 464)
            XCTAssertLessThan(fit.height, 260)
            let renderer = ImageRenderer(content: content.frame(width: 464).padding(16)
                .background(Color(red: 0.045, green: 0.05, blue: 0.062)))
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            XCTAssertEqual(image.width, 992)
            if let directory = ProcessInfo.processInfo.environment["NP_RENDER_DIR"] {
                let png = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
                try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent(companion.rawValue + ".png"))
            }
        }
    }
}
