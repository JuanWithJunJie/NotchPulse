import Foundation

/// Parse account responses and local quota events without substituting zero for missing data.
enum QuotaParser {
    typealias Object = [String: Any]

    static func object(_ data: Data) -> Object? {
        try? JSONSerialization.jsonObject(with: data) as? Object
    }

    static func number(_ raw: Any?) -> Double? {
        guard let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }

    private static func flag(_ raw: Any?) -> Bool? {
        guard let n = raw as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
        return n.boolValue
    }

    static func date(_ raw: Any?) -> Date? {
        guard let text = raw as? String else { return nil }
        return (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: .iso8601))
    }

    private static func badge(_ raw: String?) -> String? {
        guard let clean = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty else { return nil }
        return clean.prefix(1).uppercased() + clean.dropFirst().prefix(32)
    }

    private static func percentage(_ id: String, name: String, window: String, used: Double?,
                                   reset: Date?, now: Date) -> QuotaBucketDetail? {
        guard let used, (0...100).contains(used) else { return nil }
        // A cached limit cannot predict what happened after the reset.
        if let reset, reset <= now { return nil }
        let countdown = reset.map { Self.countdown(until: $0, from: now) } ?? (used == 0 ? "满额" : "未知")
        return QuotaBucketDetail(id: id, name: name, window: window, remainingFraction: (100 - used) / 100,
                                 resetTime: reset, resetCountdown: countdown)
    }

    static func countdown(until date: Date, from now: Date) -> String {
        guard let diff = Int(exactly: date.timeIntervalSince(now).rounded(.down)) else { return "未知" }
        if diff <= 0 { return "即将重置" }
        if diff < 60 { return "<1m" }
        let mins = diff / 60
        if mins < 60 { return "\(mins)m" }
        let hours = mins / 60
        if hours < 48 { return "\(hours)h\(String(format: "%02d", mins % 60))m" }
        return "\(hours / 24)d\(hours % 24)h"
    }

    static func window(_ label: String, _ bucket: QuotaBucketDetail?) -> QuotaWindow {
        QuotaWindow(label: label, percentUsed: bucket?.usedPercent, percentRemaining: bucket?.remainingPercent,
                    displayValue: bucket.map { "\($0.remainingPercent)%" } ?? "--",
                    resetCountdown: bucket?.resetCountdown ?? "")
    }

    static func codex(_ data: Data, now: Date) -> QuotaSnapshot? {
        guard let root = object(data), let limits = root["rate_limit"] as? Object else { return nil }
        return codexLimits(limits, root: root, now: now)
    }

    static func codexLimits(_ limits: Object, root: Object? = nil, now: Date) -> QuotaSnapshot? {
        let cached = root == nil
        func buckets(_ group: Object, prefix: String) -> [QuotaBucketDetail] {
            let keys = cached ? ["primary", "secondary"] : ["primary_window", "secondary_window"]
            return keys.enumerated().compactMap { index, key in
                guard let values = group[key] as? Object else { return nil }
                let seconds = number(values["limit_window_seconds"]) ??
                    number(values["window_minutes"]).map { $0 * 60 } ?? (index == 0 ? 18_000 : 604_800)
                guard (60...31_536_000).contains(seconds) else { return nil }
                let tag: String
                if seconds == 604_800 { tag = "weekly" }
                else if Int(seconds) % 3600 == 0 { tag = "\(Int(seconds) / 3600)h" }
                else { tag = "\(Int(seconds) / 60)m" }
                var reset: Date?
                if let epoch = number(values["reset_at"]) ?? number(values["resets_at"]) {
                    guard (0...253_402_300_799).contains(epoch) else { return nil }
                    reset = Date(timeIntervalSince1970: epoch)
                } else if !cached, let after = number(values["reset_after_seconds"]), (1...31_536_000).contains(after) {
                    reset = now.addingTimeInterval(after)
                }
                return percentage("\(prefix)-\(key)", name: tag == "weekly" ? "7d 周限" : "\(tag) 额度",
                                  window: tag, used: number(values["used_percent"]), reset: reset, now: now)
            }
        }
        let main = buckets(limits, prefix: "codex")
        guard !main.isEmpty else { return nil }
        let short = main.first { $0.window != "weekly" }
        let week = main.first { $0.window == "weekly" }
        let plan = badge((root ?? limits)["plan_type"] as? String)
        let title = cached ? "Codex 最近记录额度" : "Codex " + (plan.map { $0 + " " } ?? "") + "订阅额度"
        var groups = [QuotaGroupDetail(name: title, buckets: main)]
        if let review = root?["code_review_rate_limit"] as? Object {
            let extra = buckets(review, prefix: "review")
            if !extra.isEmpty { groups.append(.init(name: "Code Review 额度", buckets: extra)) }
        }
        if let credits = root?["credits"] as? Object {
            let unlimited = flag(credits["unlimited"]) == true
            let amount = decimalString(credits["balance"])
            if unlimited || (flag(credits["has_credits"]) == true && amount != nil) {
                let value = unlimited ? "无限制" : (amount ?? "--")
                let item = QuotaBucketDetail(id: "codex-credits", name: "附加 Credits", window: "balance",
                                             remainingFraction: 1, resetTime: nil, resetCountdown: "",
                                             customDisplayValue: value, subtitle: "可用附加额度")
                groups.append(.init(name: "Credits 余额", buckets: [item]))
            }
        }
        return QuotaSnapshot(shortWindow: window(short?.window ?? "5h", short), longWindow: window("7d", week),
                             groups: groups, provider: .codex, sourceLabel: cached ? "Codex 缓存额度" : "Codex 官方额度",
                             isOfficial: !cached, lastUpdated: now, planBadge: plan,
                             statusNote: flag(limits["limit_reached"]) == true ? "已达当前周期限额" : nil)
    }

    static func claude(_ data: Data, plan: String, now: Date) -> QuotaSnapshot? {
        guard let root = object(data) else { return nil }
        func bucket(_ key: String, _ name: String) -> QuotaBucketDetail? {
            guard let fields = root[key] as? Object else { return nil }
            return percentage(key, name: name, window: key == "five_hour" ? "5h" : "weekly",
                              used: number(fields["utilization"]), reset: date(fields["resets_at"]), now: now)
        }
        let short = bucket("five_hour", "5h 额度")
        let week = bucket("seven_day", "7d 周限")
        let main = [short, week].compactMap { $0 }
        guard !main.isEmpty else { return nil }
        let plan = badge(plan)
        var groups = [QuotaGroupDetail(name: "Claude " + (plan.map { $0 + " " } ?? "") + "订阅额度", buckets: main)]
        let models = [bucket("seven_day_sonnet", "Sonnet 7d"), bucket("seven_day_opus", "Opus 7d")].compactMap { $0 }
        if !models.isEmpty { groups.append(.init(name: "分模型周限", buckets: models)) }
        if let extra = root["extra_usage"] as? Object, flag(extra["is_enabled"]) == true {
            let used = number(extra["used_credits"])
            let limit = number(extra["monthly_limit"])
            var utilization = number(extra["utilization"])
            var subtitle = "已启用按量扩展"
            if let used, let limit, limit > 0, used >= 0 {
                utilization = utilization ?? (used / limit * 100)
                subtitle = String(format: "已用 $%.2f / $%.2f", used / 100, limit / 100)
            }
            if var item = percentage("claude-extra", name: "月度扩展额度", window: "monthly",
                                     used: utilization, reset: nil, now: now) {
                item.subtitle = subtitle
                groups.append(.init(name: "Extra Usage", buckets: [item]))
            }
        }
        return QuotaSnapshot(shortWindow: window("5h", short), longWindow: window("7d", week),
                             groups: groups, provider: .claudeCode, sourceLabel: "Claude 官方额度",
                             isOfficial: true, lastUpdated: now, planBadge: plan)
    }

    private static func decimalString(_ raw: Any?) -> String? {
        let value = raw as? String ?? number(raw).map { String($0) }
        guard let value, value.utf8.count <= 36, let amount = Double(value), amount.isFinite,
              value.utf8.allSatisfy({ (48...57).contains($0) || $0 == 46 || $0 == 45 }) else { return nil }
        return value
    }

    static func deepSeek(_ data: Data, now: Date) -> QuotaSnapshot? {
        guard let root = object(data), let items = root["balance_infos"] as? [Object] else { return nil }
        let valid = items.filter {
            guard let currency = $0["currency"] as? String, currency.utf8.count == 3,
                  currency.utf8.allSatisfy({ (65...90).contains($0) }) else { return false }
            return decimalString($0["total_balance"]) != nil
        }
        guard let item = valid.first(where: { $0["currency"] as? String == "CNY" }) ?? valid.first,
              let currency = item["currency"] as? String, let total = decimalString(item["total_balance"]) else { return nil }
        let symbol = currency == "CNY" ? "¥" : currency == "USD" ? "$" : currency + " "
        let details = [("充值 ", "topped_up_balance"), ("赠送 ", "granted_balance")].compactMap { label, key in
            decimalString(item[key]).map { label + symbol + $0 }
        }
        let available = flag(root["is_available"])
        let bucket = QuotaBucketDetail(id: "deepseek-balance", name: "账户总余额", window: "balance",
                                       remainingFraction: available == false ? 0 : 1,
                                       resetTime: nil, resetCountdown: "", customDisplayValue: symbol + total,
                                       subtitle: details.isEmpty ? nil : details.joined(separator: " · "))
        var balance = window("余额", nil)
        balance.displayValue = symbol + total
        return QuotaSnapshot(shortWindow: balance, longWindow: window("7d", nil),
                             groups: [.init(name: "DeepSeek 官方账户", buckets: [bucket])],
                             provider: .deepseekHarness, sourceLabel: "DeepSeek 官方余额",
                             isOfficial: true, lastUpdated: now, planBadge: available == false ? "不可用" : "API 余额",
                             statusNote: available == false ? "账户当前不可用，请检查余额与账户状态" : nil)
    }
}

extension QuotaSnapshot {
    mutating func addDeepSeekUsage(_ local: QuotaSnapshot) {
        guard provider == .deepseekHarness, !groups.isEmpty else { return }
        longWindow = local.longWindow
        let item = QuotaBucketDetail(id: "deepseek-tokens-7d", name: "近 7d Token", window: "tokens_7d",
                                     remainingFraction: 1, resetTime: nil, resetCountdown: "",
                                     customDisplayValue: longWindow.displayValue,
                                     subtitle: "近 5h \(local.shortWindow.displayValue) · 活跃会话估算")
        groups[0].buckets.append(item)
    }
}
