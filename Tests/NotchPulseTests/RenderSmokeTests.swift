import AppKit
import SwiftUI
import XCTest
@testable import NotchPulse

@MainActor
final class RenderSmokeTests: XCTestCase {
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
