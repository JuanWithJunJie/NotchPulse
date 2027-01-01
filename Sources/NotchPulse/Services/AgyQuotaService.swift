import Foundation

/// Fetches official Antigravity account quota using the documented `agy usage --json` CLI subcommand.
final class AgyQuotaService {
    // Some agy versions emit a complete document, then hang during shutdown.
    // Stop reading at the first valid document and let MonitorProcess reap the child.
    func fetchSync(executable: String? = nil, timeout: TimeInterval = 25) -> QuotaSnapshot? {
        guard let path = executable ?? findAgyExecutable(), !Task.isCancelled else { return nil }
        var env = ProcessInfo.processInfo.environment
        let extraPath = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["PATH"] = extraPath + ":" + (env["PATH"] ?? "")
        var buffer = Data()
        var snapshot: QuotaSnapshot?
        _ = MonitorProcess.run(path, arguments: ["usage", "--json"], environment: env, timeout: timeout,
                               currentDirectory: FileManager.default.temporaryDirectory) { chunk in
            guard chunk.count <= 1024 * 1024 - buffer.count else { return false }
            buffer.append(chunk)
            guard chunk.last(where: { ![9, 10, 13, 32].contains($0) }) == 125 else { return true }
            snapshot = self.parseUsageJSON(buffer)
            return snapshot == nil
        }
        return snapshot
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
                      let fraction = QuotaParser.number(b["remaining_fraction"]),
                      (0...1).contains(fraction) else { continue }

                let resetDate = QuotaParser.date(b["reset_time"])
                let validReset = resetDate.flatMap { $0.timeIntervalSince1970 > 1_000_000 ? $0 : nil }
                let countdown = validReset.map { QuotaParser.countdown(until: $0, from: now) } ?? (fraction == 1 ? "满额" : "未知")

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
        return QuotaSnapshot(
            shortWindow: QuotaParser.window("5h", primary5h),
            longWindow: QuotaParser.window("7d", primaryWeekly),
            groups: parsedGroups,
            provider: .antigravity,
            sourceLabel: "Antigravity 官方额度",
            isOfficial: true,
            lastUpdated: now
        )
    }
}
