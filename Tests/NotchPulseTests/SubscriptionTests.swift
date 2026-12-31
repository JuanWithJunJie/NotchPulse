import Foundation
import XCTest
@testable import NotchPulse

/// All fixtures, including account files, live in a unique temporary home.
/// A real network request, Keychain lookup or CLI invocation would fail the test.
final class SubscriptionTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let remote = QuotaAccess(remote: true, local: false)
    let local = QuotaAccess(remote: false, local: true)

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: home.path) { try FileManager.default.removeItem(at: home) }
    }

    @discardableResult
    private func write(_ text: String, _ path: String) throws -> URL {
        let file = home.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.path)
        return file
    }

    private func offlineClient() -> QuotaClient {
        var client = QuotaClient()
        client.home = home
        client.keychain = { XCTFail("Unexpected keychain lookup"); return nil }
        client.deepSeekEnvironment = { XCTFail("Unexpected environment lookup"); return nil }
        client.http = { _ in XCTFail("Unexpected HTTP"); return (500, Data()) }
        return client
    }

    func testNoRemoteAccessByDefaultAndMissingLocalFilesAreUnknown() async throws {
        try write(#"{"tokens":{"access_token":"synthetic"}}"#, ".codex/auth.json")
        let client = offlineClient()
        for provider: AgentSource in [.codex, .claudeCode, .deepseekHarness] {
            let result = await client.load(provider, access: local, now: now)
            XCTAssertEqual(result?.shortWindow.displayValue, "--")
            XCTAssertFalse(result?.isOfficial ?? true)
            let empty = await client.load(provider, access: .init(remote: false, local: false), now: now)
            XCTAssertNil(empty)
        }
    }

    func testCodexShortAndWeekAreIdentifiedByDurationAndCreditBalanceIsSeparate() async throws {
        try write(#"{"tokens":{"access_token":"synthetic","account_id":"account"}}"#, ".codex/auth.json")
        var client = offlineClient()
        client.http = { request in
            XCTAssertEqual(request.url?.absoluteString, "https://chatgpt.com/backend-api/wham/usage")
            XCTAssertEqual(request.value(forHTTPHeaderField: "ChatGPT-Account-Id"), "account")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer synthetic")
            return (200, Data("""
            {"plan_type":"plus","rate_limit":{"primary_window":{"used_percent":75,"limit_window_seconds":604800}},
             "credits":{"has_credits":true,"balance":"12.35"},
             "code_review_rate_limit":{"primary_window":{"used_percent":0,"reset_after_seconds":3600}}}
            """.utf8))
        }
        let q = await client.load(.codex, access: remote, now: now)
        XCTAssertEqual(q?.shortWindow.displayValue, "--")
        XCTAssertEqual(q?.longWindow.percentRemaining, 25)
        XCTAssertEqual(q?.longWindow.resetCountdown, "未知")
        XCTAssertEqual(q?.planBadge, "Plus")
        XCTAssertEqual(q?.groups.count, 3)
        XCTAssertEqual(q?.groups.last?.buckets.first?.customDisplayValue, "12.35")
        XCTAssertTrue(q?.isOfficial == true)
    }

    func testBadQuotaNumbersAndExpiredWindowsDoNotCreateFullAllowance() {
        for bad in ["{}", #"{"used_percent":false}"#, #"{"used_percent":101}"#,
                    #"{"used_percent":2,"window_minutes":9223372036854775807}"#,
                    #"{"used_percent":98,"reset_at":1799999999}"#] {
            let data = Data(#"{"rate_limit":{"primary_window":\#(bad)}}"#.utf8)
            XCTAssertNil(QuotaParser.codex(data, now: now))
        }
        let data = Data(#"{"five_hour":{"utilization":true},"seven_day":{"utilization":92,"resets_at":"2020-01-01T00:00:00Z"}}"#.utf8)
        XCTAssertNil(QuotaParser.claude(data, plan: "", now: now))
        XCTAssertNil(QuotaParser.deepSeek(Data(#"{"balance_infos":[{"currency":"CNY","total_balance":"NaN"}]}"#.utf8), now: now))
    }

    func testCodexFallbackUsesRecentRateLimitEvenWithPartialFinalRecord() async throws {
        try write(#"{"tokens":{"access_token":"synthetic"}}"#, ".codex/auth.json")
        let time = ISO8601DateFormatter().string(from: now.addingTimeInterval(-10))
        try write("""
        {"type":"event_msg","timestamp":"\(time)","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":55,"window_minutes":300,"resets_at":1800001200}}}}
        {"type":"event_msg"
        """, ".codex/sessions/one.jsonl")
        var client = offlineClient()
        client.http = { _ in (401, Data()) }
        let q = await client.load(.codex, access: .init(remote: true, local: true), now: now)
        XCTAssertEqual(q?.shortWindow.percentRemaining, 45)
        XCTAssertEqual(q?.shortWindow.resetCountdown, "20m")
        XCTAssertEqual(q?.lastUpdated, now.addingTimeInterval(-10))
        XCTAssertFalse(q?.isOfficial ?? true)
        let expired = await client.load(.codex, access: local, now: now.addingTimeInterval(1200))
        XCTAssertEqual(expired?.shortWindow.displayValue, "--")
        let noLocal = await client.load(.codex, access: remote, now: now)
        XCTAssertEqual(noLocal?.shortWindow.displayValue, "--")
    }

    func testClaudeUsageDeduplicatesMessagesAndExpiresWithoutWrites() async throws {
        let time = ISO8601DateFormatter().string(from: now)
        let text = """
        {"type":"assistant","timestamp":"\(time)","message":{"id":"m","usage":{"input_tokens":4,"output_tokens":3}}}
        {"type":"assistant","timestamp":"\(time)","message":{"id":"m","usage":{"input_tokens":4,"output_tokens":5,"cache_read_input_tokens":10,"cache_creation_input_tokens":1}}}
        {"type":"assistant","timestamp":"\(time)","message":{"id":"bad","usage":{"input_tokens":9223372036854775807}}}
        {"type":"assistant"
        """
        try write(text, ".claude/projects/project/one.jsonl")
        let client = offlineClient()
        let first = await client.load(.claudeCode, access: local, now: now)
        XCTAssertEqual(first?.shortWindow.displayValue, "20")
        XCTAssertNil(first?.longWindow.percentRemaining)
        let later = await client.load(.claudeCode, access: local, now: now.addingTimeInterval(18_001))
        XCTAssertEqual(later?.shortWindow.displayValue, "0")
        XCTAssertEqual(later?.longWindow.displayValue, "20")
        let expired = await client.load(.claudeCode, access: local, now: now.addingTimeInterval(604_801))
        XCTAssertEqual(expired?.longWindow.displayValue, "--")
    }

    func testClaudeKeychainFallbackAndModelPools() async throws {
        var client = offlineClient()
        client.keychain = { Data(#"{"claudeAiOauth":{"accessToken":"fixture","subscriptionType":"max"}}"#.utf8) }
        client.http = { request in
            XCTAssertEqual(request.url?.host, "api.anthropic.com")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
            return (200, Data("""
            {"five_hour":{"utilization":25,"resets_at":"2027-01-15T09:00:00.123Z"},
             "seven_day_opus":{"utilization":83},
             "extra_usage":{"is_enabled":true,"monthly_limit":400,"used_credits":100}}
            """.utf8))
        }
        let q = await client.load(.claudeCode, access: remote, now: now)
        XCTAssertEqual(q?.planBadge, "Max")
        XCTAssertEqual(q?.shortWindow.percentRemaining, 75)
        XCTAssertEqual(q?.shortWindow.resetCountdown, "1h00m")
        XCTAssertNil(q?.longWindow.percentRemaining)
        XCTAssertEqual(q?.groups.count, 3)
        XCTAssertEqual(q?.groups.last?.buckets.first?.usedPercent, 25)
    }

    func testDeepSeekLocalSwitchDoesNotLeakTokensIntoBalance() async throws {
        try write("DEEPSEEK_API_KEY: 'only-a-fixture' # comment", ".dsh/.credentials.yaml")
        try write(#"{"record":{"rows":{"timeContext":{"val":{"lastMessageTime":1800000000000}},"tokenUsage":{"val":{"totals":{"uncachedInputTokens":19,"outputTokens":2}}}}}}"#,
                  ".dsh/storages/session_projcache/sessions/a.json")
        var client = offlineClient()
        client.deepSeekEnvironment = { nil }
        client.http = { request in
            XCTAssertEqual(request.url?.absoluteString, "https://api.deepseek.com/user/balance")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer only-a-fixture")
            return (200, Data(#"{"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"1.00"},{"currency":"CNY","total_balance":"12.30","topped_up_balance":"12.30"}]}"#.utf8))
        }
        let q = await client.load(.deepseekHarness, access: remote, now: now)
        XCTAssertEqual(q?.shortWindow.displayValue, "¥12.30")
        XCTAssertEqual(q?.longWindow.displayValue, "--")
        XCTAssertEqual(q?.groups.first?.buckets.count, 1)
        let both = await client.load(.deepseekHarness, access: .init(remote: true, local: true), now: now)
        XCTAssertEqual(both?.longWindow.displayValue, "21")
        XCTAssertEqual(both?.groups.first?.buckets.count, 2)
        let cached = await client.load(.deepseekHarness, access: local, now: now)
        XCTAssertEqual(cached?.shortWindow.displayValue, "21")
        XCTAssertEqual(cached?.planBadge, "活跃会话估算")
    }

    func testAccountHeadersCannotContainNewlinesAndProxyIsNeverTheDestination() async throws {
        try write(#"{"tokens":{"access_token":"one\ntwo"}}"#, ".codex/auth.json")
        try write(#"{"env":{"ANTHROPIC_BASE_URL":"https://private.example.invalid"}}"#, ".claude/settings.json")
        var client = offlineClient()
        client.keychain = { nil }
        let codex = await client.load(.codex, access: remote, now: now)
        XCTAssertFalse(codex?.isOfficial ?? true)
        let claude = await client.load(.claudeCode, access: remote, now: now)
        XCTAssertEqual(claude?.planBadge, "中转代理")
        XCTAssertFalse(claude?.statusNote?.contains("private") ?? true)
    }

    func testAgyReturnsACompleteSnapshotEvenWhenTheChildHangs() throws {
        let script = try write("""
        #!/bin/sh
        printf '%s' '{"command":{"data":{"groups":[{"buckets":[{"window":"5h","remaining_fraction":0.43}]}]}}}'
        exec /bin/sleep 5
        """, "fake-agy")
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        let result = AgyQuotaService().fetchSync(executable: script.path, timeout: 2)
        XCTAssertEqual(result?.shortWindow.percentRemaining, 43)
    }
}
