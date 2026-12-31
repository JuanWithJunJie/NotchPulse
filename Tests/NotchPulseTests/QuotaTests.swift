import Foundation
import XCTest
@testable import NotchPulse

final class QuotaTests: XCTestCase {
    private func parse(_ buckets: String) -> QuotaSnapshot? {
        let json = #"{"command":{"data":{"groups":[{"name":"Gemini","buckets":[\#(buckets)]}]}}}"#
        return AgyQuotaService(state: nil).parseUsageJSON(Data(json.utf8))
    }

    func testMissingQuotaIsNotFullOrCopiedFromTheOtherWindow() throws {
        let snapshot = try XCTUnwrap(parse(#"{"window":"5h","remaining_fraction":0.25},{"window":"weekly"}"#))
        XCTAssertEqual(snapshot.shortWindow.percentRemaining, 25)
        XCTAssertEqual(snapshot.shortWindow.resetCountdown, "未知")
        XCTAssertNil(snapshot.longWindow.percentRemaining)
        XCTAssertEqual(snapshot.longWindow.displayValue, "--")
        XCTAssertNil(parse(#"{"window":"5h","remaining_fraction":true}"#))
        XCTAssertNil(parse(#"{"window":"weekly","remaining_fraction":1.5}"#))
        XCTAssertNil(parse(#"{"window":"monthly","remaining_fraction":0.4}"#))
    }

    func testFullAndExhaustedQuotaAreValid() throws {
        let snapshot = try XCTUnwrap(parse(#"{"window":"5h","remaining_fraction":0},{"window":"7d","remaining_fraction":1}"#))
        XCTAssertEqual(snapshot.shortWindow.percentUsed, 100)
        XCTAssertEqual(snapshot.longWindow.percentRemaining, 100)
        XCTAssertEqual(snapshot.longWindow.resetCountdown, "满额")
    }

    func testProcessDrainsLargeOutputAndRejectsOversizedOrFailedResults() {
        let args = ["-c", "262144", "/dev/zero"]
        XCTAssertEqual(MonitorProcess.output("/usr/bin/head", arguments: args, timeout: 5)?.count, 262144)
        XCTAssertNil(MonitorProcess.output("/usr/bin/head", arguments: args, timeout: 5, limit: 1024))
        XCTAssertNil(MonitorProcess.output("/usr/bin/false", arguments: [], timeout: 5))
        XCTAssertNil(MonitorProcess.output("/bin/sleep", arguments: ["2"], timeout: 0.1))
    }
}
