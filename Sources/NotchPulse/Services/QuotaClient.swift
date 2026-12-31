import Foundation
import LocalAuthentication
import Security

/// Only opt-in account queries use credentials. Keep them out of command arguments,
/// status payloads, persistent caches, cookies, redirect targets and error messages.
struct QuotaClient {
    typealias HTTP = (URLRequest) async throws -> (Int, Data)
    var home = FileManager.default.homeDirectoryForCurrentUser
    var http: HTTP = QuotaHTTP.get
    var keychain: () -> Data? = QuotaClient.claudeKeychain
    var deepSeekEnvironment: () -> String? = { ProcessInfo.processInfo.environment["DEEPSEEK_API_KEY"] }
    private(set) var local = LocalQuotaReader()

    func load(_ provider: AgentSource, access: QuotaAccess, now: Date = Date()) async -> QuotaSnapshot? {
        guard !Task.isCancelled, access.remote || access.local else { return nil }
        if provider == .antigravity {
            guard access.remote else { return nil }
            return AgyQuotaService().fetchSync()
        }
        var note = "未开启账户同步"
        if access.remote {
            if let query = accountQuery(provider) {
                do {
                    try Task.checkCancellation()
                    let (status, body) = try await http(query.request)
                    try Task.checkCancellation()
                    if status == 200 {
                        var parsed: QuotaSnapshot?
                        switch provider {
                        case .codex: parsed = QuotaParser.codex(body, now: now)
                        case .claudeCode: parsed = QuotaParser.claude(body, plan: query.plan, now: now)
                        case .deepseekHarness: parsed = QuotaParser.deepSeek(body, now: now)
                        default: break
                        }
                        if var parsed {
                            if provider == .deepseekHarness, access.local,
                               let tokens = await local.deepSeek(home: home, now: now) {
                                parsed.addDeepSeekUsage(tokens)
                            }
                            return parsed
                        }
                        note = "账户返回的额度数据不可用"
                    } else if [401, 403].contains(status) {
                        note = "账户授权不可用，请在对应客户端检查登录状态"
                    } else if status == 429 {
                        note = "请求受限，稍后重试"
                    } else {
                        note = "额度同步失败（HTTP \(status)）"
                    }
                } catch {
                    note = "暂时无法连接额度服务"
                }
            } else {
                note = "未找到可用的登录凭据"
                if provider == .claudeCode, usesClaudeProxy() {
                    note = "当前使用中转代理，未找到可用的 Claude 订阅"
                }
            }
        }
        guard !Task.isCancelled else { return nil }
        var snapshot: QuotaSnapshot?
        if access.local {
            switch provider {
            case .codex: snapshot = await local.codex(home: home, now: now)
            case .claudeCode: snapshot = await local.claude(home: home, now: now)
            case .deepseekHarness: snapshot = await local.deepSeek(home: home, now: now)
            default: break
            }
        }
        var result = snapshot ?? .placeholder(for: provider)
        result.statusNote = note + (snapshot == nil && access.local ? "，暂无本地记录" : "")
        if provider == .claudeCode && note.contains("中转代理") { result.planBadge = "中转代理" }
        return result
    }

    private struct Query {
        let request: URLRequest
        let plan: String
    }

    private func accountQuery(_ provider: AgentSource) -> Query? {
        var endpoint: String
        var token: String?
        var plan = ""
        var headers = ["Accept": "application/json", "User-Agent": "NotchPulse/1.0"]
        switch provider {
        case .codex:
            endpoint = "https://chatgpt.com/backend-api/wham/usage"
            guard let data = Self.smallFile(home.appendingPathComponent(".codex/auth.json")),
                  let tokens = QuotaParser.object(data)?["tokens"] as? [String: Any] else { return nil }
            token = tokens["access_token"] as? String
            if let account = tokens["account_id"] as? String, !account.isEmpty {
                guard Self.headerSafe(account) else { return nil }
                headers["ChatGPT-Account-Id"] = account
            }
        case .claudeCode:
            endpoint = "https://api.anthropic.com/api/oauth/usage"
            let file = Self.smallFile(home.appendingPathComponent(".claude/.credentials.json"))
            guard let creds = file.flatMap(Self.claudeLogin) ?? keychain().flatMap(Self.claudeLogin) else { return nil }
            token = creds.token
            plan = creds.plan
            headers["anthropic-beta"] = "oauth-2025-04-20"
        case .deepseekHarness:
            endpoint = "https://api.deepseek.com/user/balance"
            if let value = deepSeekEnvironment(), !value.isEmpty {
                token = value
            } else if let file = Self.smallFile(home.appendingPathComponent(".dsh/.credentials.yaml")) {
                token = Self.deepSeekKey(in: String(decoding: file, as: UTF8.self))
            }
        default: return nil
        }
        guard let token, Self.headerSafe(token), let url = URL(string: endpoint) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        headers["Authorization"] = "Bearer \(token)"
        request.allHTTPHeaderFields = headers
        return Query(request: request, plan: plan)
    }

    private static func headerSafe(_ text: String) -> Bool {
        (1...16_384).contains(text.utf8.count) && text.utf8.allSatisfy { (33...126).contains($0) }
    }

    static func smallFile(_ file: URL, limit: Int = 1_048_576) -> Data? {
        guard let info = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize, size <= limit,
              let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: limit + 1), data.count <= limit else { return nil }
        return data
    }

    private static func claudeLogin(_ data: Data) -> (token: String, plan: String)? {
        guard let oauth = QuotaParser.object(data)?["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, headerSafe(token) else { return nil }
        return (token, oauth["subscriptionType"] as? String ?? "")
    }

    private static func claudeKeychain() -> Data? {
        let context = LAContext()
        context.interactionNotAllowed = true
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Claude Code-credentials",
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnData as String: true,
            kSecUseAuthenticationContext as String: context
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
    }

    private func usesClaudeProxy() -> Bool {
        guard let data = Self.smallFile(home.appendingPathComponent(".claude/settings.json")),
              let env = QuotaParser.object(data)?["env"] as? [String: Any],
              let value = env["ANTHROPIC_BASE_URL"] as? String,
              let host = URL(string: value)?.host?.lowercased() else { return false }
        return host != "anthropic.com" && !host.hasSuffix(".anthropic.com")
    }

    static func deepSeekKey(in yaml: String) -> String? {
        for line in yaml.split(whereSeparator: \.isNewline) {
            let key = "DEEPSEEK_API_KEY:"
            let text = line.trimmingCharacters(in: .whitespaces)
            guard text.hasPrefix(key) else { continue }
            var value = text.dropFirst(key.count).trimmingCharacters(in: .whitespaces)
            if let comment = value.range(of: " #") { value = String(value[..<comment.lowerBound]) }
            value = value.trimmingCharacters(in: .whitespaces)
            if value.count >= 2, let first = value.first, first == value.last, first == "\"" || first == "'" {
                value = String(value.dropFirst().dropLast())
            }
            guard !value.hasPrefix("keychain"), !value.hasPrefix("ref:"), headerSafe(value) else { return nil }
            return value
        }
        return nil
    }
}

final class QuotaHTTP: NSObject, URLSessionTaskDelegate {
    static func get(_ request: URLRequest) async throws -> (Int, Data) {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config, delegate: QuotaHTTP(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        guard http.statusCode == 200 else { return (http.statusCode, Data()) }
        let limit = 1_048_576
        guard response.expectedContentLength <= limit else { throw URLError(.dataLengthExceedsMaximum) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return (http.statusCode, data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
