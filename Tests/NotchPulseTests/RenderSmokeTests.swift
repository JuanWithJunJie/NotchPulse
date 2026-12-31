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
}
