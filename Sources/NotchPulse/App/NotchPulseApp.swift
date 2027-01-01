import AppKit
import SwiftUI

@main
struct NotchPulseMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        // NSApplication.delegate is weak. Keep the owner of all monitors alive
        // for the full event loop, including optimized release builds.
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = AppState()
    private var windowController: NotchWindowController?
    private var antigravityMonitor: AntigravityMonitor?
    private var multiAgentMonitor: MultiAgentMonitor?
    private var quotaService: SubscriptionQuotaService?
    private var webhookServer: LocalWebhookServer?
    private var activityToken: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "NotchPulse live agent session monitoring and audio notifications"
        )

        windowController = NotchWindowController(state: state)

        let agMonitor = AntigravityMonitor(state: state)
        agMonitor.start()
        antigravityMonitor = agMonitor

        let multiMonitor = MultiAgentMonitor(state: state)
        multiMonitor.start()
        multiAgentMonitor = multiMonitor

        let quotaSvc = SubscriptionQuotaService(state: state)
        state.onRequestQuotaRefresh = { [weak quotaSvc] in
            quotaSvc?.refreshNow(force: true)
        }
        state.onRequestQuotaDebouncedRefresh = { [weak quotaSvc] in
            quotaSvc?.refreshNow(force: false)
        }
        state.onQuotaAccessChanged = { [weak quotaSvc] in
            quotaSvc?.accessChanged(for: $0)
        }
        quotaSvc.start()
        quotaService = quotaSvc

        let server = LocalWebhookServer(state: state, port: state.serverPort)
        server.start()
        webhookServer = server
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if state.isExpanded {
            windowController?.collapse(forceUnpin: true)
        } else {
            windowController?.expand(pin: true, focusKeyboard: true, playExpandSound: true)
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        antigravityMonitor?.stop()
        multiAgentMonitor?.stop()
        quotaService?.stop()
        webhookServer?.stop()
        HotKeyService.shared.unregister()
        if let token = activityToken {
            ProcessInfo.processInfo.endActivity(token)
        }
    }
}
