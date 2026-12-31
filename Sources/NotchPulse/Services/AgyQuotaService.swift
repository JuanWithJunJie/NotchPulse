import Foundation

/// Fetches official Antigravity account quota using the documented `agy usage --json` CLI subcommand.
/// Polls on startup, every 90 seconds, and on debounced turn completion / manual refresh.
final class AgyQuotaService {
    private weak var state: AppState?
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "com.notchpulse.agy-quota", qos: .utility)

    private var lastFetchAt: Date = .distantPast

    private let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private let isoBasic: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    init(state: AppState?) {
        self.state = state
    }

    func start() {
        refreshNow(force: true)
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 90, repeating: 90)
        timer.setEventHandler { [weak self] in
            self?.refreshNow(force: false)
        }
        timer.resume()
        self.timer = timer
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    func refreshNow(force: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            if !force && Date().timeIntervalSince(self.lastFetchAt) < 25 { return }
            let agyPath = self.findAgyExecutable()
            let enabled = DispatchQueue.main.sync {
                guard let state = self.state, state.monitorAgyQuota else { return false }
                state.isRefreshingQuota = agyPath != nil
                return true
            }
            guard enabled else { return }
            let snapshot = agyPath.flatMap { path -> QuotaSnapshot? in
                var env = ProcessInfo.processInfo.environment
                let extraPath = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
                env["PATH"] = extraPath + ":" + (env["PATH"] ?? "")
                let data = MonitorProcess.output(path, arguments: ["usage", "--json"], environment: env, timeout: 20)
                return data.flatMap(self.parseUsageJSON)
            }
            self.lastFetchAt = Date()
            DispatchQueue.main.async { [weak self] in
                guard let state = self?.state else { return }
                state.isRefreshingQuota = false
                if state.monitorAgyQuota { state.updateAgyQuota(snapshot) }
            }
        }
    }

    private func findAgyExecutable() -> String? {
        let home = NSHomeDirectory()
        let candidates = [
            "\(home)/.local/bin/agy",
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy",
            "\(home)/.gemini/antigravity/bin/agy"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func parseUsageJSON(_ data: Data) -> QuotaSnapshot? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let command = root["command"] as? [String: Any],
              let cmdData = command["data"] as? [String: Any],
              let rawGroups = cmdData["groups"] as? [[String: Any]] else {
            return nil
        }

        let now = Date()
        var parsedGroups: [QuotaGroupDetail] = []

        var primary5h: QuotaBucketDetail?
        var primaryWeekly: QuotaBucketDetail?

        for g in rawGroups {
            let groupName = g["name"] as? String ?? "Models"
            let rawBuckets = g["buckets"] as? [[String: Any]] ?? []
            var buckets: [QuotaBucketDetail] = []

            for b in rawBuckets {
                let id = b["id"] as? String ?? UUID().uuidString
                let name = b["name"] as? String ?? ""
                let rawWindow = (b["window"] as? String ?? "").lowercased()
                let window = rawWindow == "7d" ? "weekly" : rawWindow
                guard window == "5h" || window == "weekly",
                      let value = b["remaining_fraction"] as? NSNumber,
                      CFGetTypeID(value) != CFBooleanGetTypeID(),
                      (0...1).contains(value.doubleValue) else { continue }
                let fraction = value.doubleValue

                let resetStr = b["reset_time"] as? String
                let resetDate = resetStr.flatMap { parseDate($0) }
                let validReset = resetDate.flatMap { $0.timeIntervalSince1970 > 1_000_000 ? $0 : nil }
                let countdown = validReset.map { formatCountdown(until: $0, from: now) } ?? (fraction == 1 ? "满额" : "未知")

                let detail = QuotaBucketDetail(
                    id: id,
                    name: name,
                    window: window,
                    remainingFraction: fraction,
                    resetTime: validReset,
                    resetCountdown: countdown
                )
                buckets.append(detail)

                // Prioritize Gemini Models (or first group) for the compact top-left notch bar
                let isGemini = groupName.lowercased().contains("gemini") || id.lowercased().contains("gemini")
                if window == "5h" && (primary5h == nil || isGemini) {
                    primary5h = detail
                } else if window == "weekly" && (primaryWeekly == nil || isGemini) {
                    primaryWeekly = detail
                }
            }

            if !buckets.isEmpty {
                parsedGroups.append(QuotaGroupDetail(name: groupName, buckets: buckets))
            }
        }

        guard primary5h != nil || primaryWeekly != nil else { return nil }
        func window(_ label: String, _ bucket: QuotaBucketDetail?) -> QuotaWindow {
            QuotaWindow(
                label: label,
                percentUsed: bucket?.usedPercent,
                percentRemaining: bucket?.remainingPercent,
                displayValue: bucket.map { "\($0.remainingPercent)%" } ?? "--",
                resetCountdown: bucket?.resetCountdown ?? ""
            )
        }
        return QuotaSnapshot(
            shortWindow: window("5h", primary5h),
            longWindow: window("7d", primaryWeekly),
            groups: parsedGroups,
            provider: .antigravity,
            sourceLabel: "Antigravity 官方额度",
            isOfficial: true,
            lastUpdated: now
        )
    }

    private func parseDate(_ raw: String) -> Date? {
        isoFrac.date(from: raw) ?? isoBasic.date(from: raw)
    }

    private func formatCountdown(until target: Date, from now: Date) -> String {
        let diff = max(0, Int(target.timeIntervalSince(now)))
        if diff == 0 { return "即将重置" }
        if diff < 60 { return "<1m" }
        let mins = diff / 60
        if mins < 60 { return "\(mins)m" }
        let hours = mins / 60
        let remMins = mins % 60
        if hours < 48 { return "\(hours)h\(String(format: "%02d", remMins))m" }
        let days = hours / 24
        let remHours = hours % 24
        return "\(days)d\(remHours)h"
    }
}
