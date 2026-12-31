import XCTest
@testable import NotchPulse

final class HTTPRequestTests: XCTestCase {
    func testFragmentedUTF8AndHeaderBoundary() throws {
        let body = #"{"title":"编译 👋"}"#
        let message = "POST /api/event?mode=test HTTP/1.1\r\nHost: 127.0.0.1:17890\r\nContent-Type: application/json; charset=utf-8\r\ncontent-length: \(body.utf8.count)\r\n\r\n" + body
        var reader = LocalHTTPRequest.Reader()
        for byte in message.utf8.dropLast() {
            XCTAssertNil(try reader.read(Data([byte])))
        }
        let result = try XCTUnwrap(reader.read(Data(message.utf8.suffix(1)), eof: true))
        XCTAssertEqual(result.method, "POST")
        XCTAssertEqual(result.path, "/api/event")
        XCTAssertEqual(result.body, Data(body.utf8))
    }

    func testRejectsTruncatedAmbiguousAndOutOfBoundsRequests() {
        for length in ["-1", "+2", "two", "0", "3", "1", "9223372036854775807", "1048577",
                       "2\r\nContent-Length: 2", "2\r\nTransfer-Encoding: chunked"] {
            var reader = LocalHTTPRequest.Reader()
            let text = "POST /api/event HTTP/1.1\r\nHost: localhost\r\nContent-Type: application/json\r\nContent-Length: \(length)\r\n\r\n{}"
            XCTAssertThrowsError(try reader.read(Data(text.utf8), eof: true), length)
        }
        var reader = LocalHTTPRequest.Reader()
        XCTAssertThrowsError(try reader.read(Data(repeating: 65, count: 17_000)))
    }

    func testBrowserRequestsAndUnexpectedHostsAreRefused() {
        for fields in ["Host: example.org", "Host: 127.0.0.1.evil.invalid", "Host: localhost\r\nOrigin: null",
                       "Host: 127.0.0.1\r\nSec-Fetch-Site: cross-site", "Host: localhost\r\nHost: localhost"] {
            var reader = LocalHTTPRequest.Reader()
            XCTAssertThrowsError(try reader.read(Data("GET /api/status HTTP/1.1\r\n\(fields)\r\n\r\n".utf8)))
        }
        var reader = LocalHTTPRequest.Reader()
        let request = "POST /api/event HTTP/1.1\r\nHost: localhost\r\nContent-Type: text/plain\r\nContent-Length: 2\r\n\r\n{}"
        XCTAssertThrowsError(try reader.read(Data(request.utf8))) {
            XCTAssertEqual($0 as? LocalHTTPRequest.Failure, .jsonRequired)
        }
    }
}
