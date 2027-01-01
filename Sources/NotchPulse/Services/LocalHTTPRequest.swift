import Foundation

/// One fixed-length request per connection. Never route a partial or ambiguous body.
struct LocalHTTPRequest {
    let method: String
    let path: String
    let body: Data

    enum Failure: String, Error {
        case badRequest = "400 Bad Request"
        case forbidden = "403 Forbidden"
        case tooLarge = "413 Payload Too Large"
        case jsonRequired = "415 Unsupported Media Type"
        case headerTooLarge = "431 Request Header Fields Too Large"
    }

    struct Reader {
        private static let separator = Data("\r\n\r\n".utf8)
        private static let headerLimit = 16 * 1024
        private static let bodyLimit = 1024 * 1024
        private var buffer = Data()
        private var header: (method: String, path: String, length: Int)?

        mutating func read(_ data: Data, eof: Bool = false) throws -> LocalHTTPRequest? {
            let searchFrom = max(0, buffer.count - 3)
            buffer.append(data)
            if header == nil {
                guard let end = buffer.range(of: Self.separator, in: searchFrom..<buffer.endIndex) else {
                    if buffer.count > Self.headerLimit { throw Failure.headerTooLarge }
                    if eof { throw Failure.badRequest }
                    return nil
                }
                guard end.upperBound <= Self.headerLimit else { throw Failure.headerTooLarge }
                guard let text = String(data: buffer[..<end.lowerBound], encoding: .utf8) else {
                    throw Failure.badRequest
                }
                header = try parseHeader(text)
                buffer = Data(buffer[end.upperBound...])
            }
            guard let header else { throw Failure.badRequest }
            guard buffer.count <= header.length else { throw Failure.badRequest }
            if buffer.count < header.length {
                if eof { throw Failure.badRequest }
                return nil
            }
            return LocalHTTPRequest(method: header.method, path: header.path, body: buffer)
        }

        private func parseHeader(_ text: String) throws -> (String, String, Int) {
            let lines = text.components(separatedBy: "\r\n")
            let parts = lines[0].split(separator: " ")
            guard parts.count == 3, ["HTTP/1.0", "HTTP/1.1"].contains(parts[2]),
                  parts[1].hasPrefix("/") else { throw Failure.badRequest }
            var fields: [String: String] = [:]
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":"), colon != line.startIndex,
                      !line.contains(where: { $0.isNewline }) else { throw Failure.badRequest }
                let name = line[..<colon].lowercased()
                guard !name.contains(where: { $0.isWhitespace }) else { throw Failure.badRequest }
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if ["content-length", "content-type", "host"].contains(name), fields[name] != nil {
                    throw Failure.badRequest
                }
                fields[name] = value
            }

            // The API is for local command-line clients, never browser-originated requests.
            guard fields["origin"] == nil, fields["sec-fetch-site"] == nil,
                  let host = fields["host"]?.lowercased() else { throw Failure.forbidden }
            let authority = host.split(separator: ":", omittingEmptySubsequences: false)
            guard (authority.count == 1 || (authority.count == 2 && UInt16(authority[1]) != nil)),
                  ["localhost", "127.0.0.1"].contains(authority[0]) else { throw Failure.forbidden }
            guard fields["transfer-encoding"] == nil else { throw Failure.badRequest }
            let lengthText = fields["content-length"] ?? "0"
            guard lengthText.utf8.allSatisfy({ (48...57).contains($0) }),
                  let length = Int(lengthText) else { throw Failure.badRequest }
            guard length <= Self.bodyLimit else { throw Failure.tooLarge }
            if parts[0] == "POST" {
                guard length > 0 else { throw Failure.badRequest }
                let mediaType = fields["content-type"]?.components(separatedBy: ";").first
                guard mediaType?.trimmingCharacters(in: .whitespaces).lowercased() == "application/json"
                    else { throw Failure.jsonRequired }
            }
            return (String(parts[0]), String(parts[1].prefix { $0 != "?" }), length)
        }
    }
}
