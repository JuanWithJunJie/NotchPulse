import AppKit
import SwiftUI
import XCTest
@testable import NotchPulse

@MainActor
final class RenderSmokeTests: XCTestCase {
    func testAmbientMotionResumesAfterReactionWithoutParentUpdates() async throws {
        _ = NSApplication.shared
        try XCTSkipIf(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || NSScreen.main == nil,
                      "Ambient motion requires an active display with motion enabled")
        let bounds = NSRect(x: 0, y: 0, width: 66, height: 66)
        let panel = NSPanel(contentRect: bounds, styleMask: [.nonactivatingPanel, .borderless],
                            backing: .buffered, defer: false)
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0.02
        let host = NSHostingView(rootView: SoftMascotView(source: .codex, activity: .running, size: 66))
        panel.contentView = host
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }

        func snapshot() throws -> Data {
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: bounds))
            host.cacheDisplay(in: bounds, to: bitmap)
            return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        }

        // A working pose model alone cannot detect a stalled SwiftUI timeline.
        for cue: PixelCue in [.click, .encore] {
            let reaction = PixelReaction(cue)
            host.rootView = SoftMascotView(source: .codex, activity: .running, size: 66,
                                           reaction: reaction)
            let end = try XCTUnwrap(reaction.dates(reduced: false).last)
            try await Task.sleep(for: .seconds(end.timeIntervalSinceNow + 0.2))
            var frames = Set<Data>()
            for _ in 0..<5 {
                try await Task.sleep(for: .milliseconds(120))
                frames.insert(try snapshot())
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
