import AppKit
import SwiftUI
import Combine

final class FloatingNotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class NotchWindowController: NSObject {
    private let state: AppState
    private var panel: FloatingNotchPanel?
    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()

    private var globalMouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?

    private var expandIntentTask: DispatchWorkItem?
    private var collapseGraceTask: DispatchWorkItem?
    private var shrinkFrameTask: DispatchWorkItem?
    private var autoExpandTimer: Timer?
    private var visibilityWatchdog: Timer?
    private var autoExpandDeadline: Date?
    private var autoExpandDuration: TimeInterval = 10.0

    private var currentVisualSize: CGSize = CGSize(width: 220, height: 32)
    private var expandedCanvasSize: CGSize {
        let screenMaxH = (targetScreen()?.frame.height ?? 900) - 90
        let neededH = max(560, min(screenMaxH, currentVisualSize.height + 64))
        return CGSize(width: 616, height: neededH)
    }

    init(state: AppState) {
        self.state = state
        super.init()
        detectNotchGeometry()
        setupPanel()
        setupStatusBarItem()
        setupMouseAndKeyMonitors()
        setupGlobalHotKey()
        observeState()
        observeScreenAndSpaceChanges()
        startVisibilityWatchdog()

        // Default is collapsed; auto-expand for 10s when a session needs human action or finishes
        state.onRequestAutoExpand = { [weak self] duration in
            self?.autoExpandForEvent(duration: duration)
        }
    }

    deinit {
        if let m = globalMouseMonitor { NSEvent.removeMonitor(m) }
        if let m = localMouseMonitor { NSEvent.removeMonitor(m) }
        if let m = globalClickMonitor { NSEvent.removeMonitor(m) }
        if let m = localKeyMonitor { NSEvent.removeMonitor(m) }
        HotKeyService.shared.unregister()
    }

    // MARK: - Screen & Physical Notch Detection

    private func targetScreen() -> NSScreen? {
        if let notched = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) {
            return notched
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func detectNotchGeometry() {
        guard let screen = targetScreen() else { return }
        let topInset = screen.safeAreaInsets.top
        if topInset > 0 {
            state.hasHardwareNotch = true
            state.hardwareNotchHeight = topInset

            if let left = screen.auxiliaryTopLeftArea,
               let right = screen.auxiliaryTopRightArea {
                let exactNotchWidth = screen.frame.width - left.width - right.width
                state.hardwareNotchWidth = max(150, min(260, exactNotchWidth))
            } else {
                state.hardwareNotchWidth = 188
            }
        } else {
            state.hasHardwareNotch = false
            state.hardwareNotchHeight = 28
            state.hardwareNotchWidth = 148
        }
    }

    private func frameFor(canvasSize: CGSize) -> NSRect {
        guard let screen = targetScreen() else {
            return NSRect(x: 400, y: 600, width: canvasSize.width, height: canvasSize.height)
        }
        let sf = screen.frame
        let x = round(sf.midX - canvasSize.width / 2)
        let y = round(sf.maxY - canvasSize.height)
        return NSRect(x: x, y: y, width: canvasSize.width, height: canvasSize.height)
    }

    private func interactiveHitRect(expanded: Bool) -> NSRect {
        guard let screen = targetScreen() else { return .zero }
        let sf = screen.frame
        if expanded {
            let w = max(560, currentVisualSize.width) + 16
            let h = max(92, currentVisualSize.height) + 14
            return NSRect(x: sf.midX - w / 2, y: sf.maxY - h, width: w, height: h)
        } else {
            let w = max(state.hardwareNotchWidth + 44, currentVisualSize.width + 20)
            let h = max(state.hardwareNotchHeight + 8, 38)
            return NSRect(x: sf.midX - w / 2, y: sf.maxY - h, width: w, height: h)
        }
    }

    // MARK: - Panel, Status Item & Global HotKey

    private func setupPanel() {
        let compactCanvas = compactCanvasSize()
        let panel = FloatingNotchPanel(
            contentRect: frameFor(canvasSize: compactCanvas),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 3)
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = false

        let rootView = NotchRootView(
            onVisualSizeChanged: { [weak self] newSize in
                guard let self else { return }
                self.currentVisualSize = newSize
                if self.state.isExpanded {
                    // Dynamically grow transparent NSPanel canvas if content exceeds current frame height
                    if let panel = self.panel, newSize.height + 36 > panel.frame.height {
                        self.resizePanelImmediately(to: self.expandedCanvasSize)
                    }
                } else if self.shrinkFrameTask == nil {
                    self.resizePanelImmediately(to: self.compactCanvasSize())
                }
            },
            onCollapse: { [weak self] in
                self?.collapse(forceUnpin: true)
            },
            onTapCollapsed: { [weak self] in
                self?.expand(pin: false, focusKeyboard: true)
            }
        )
        .environmentObject(state)

        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = hosting
        panel.orderFrontRegardless()

        self.panel = panel
    }

    private func compactCanvasSize() -> CGSize {
        let w = max(state.hardwareNotchWidth + 146, currentVisualSize.width + 24)
        let h = max(state.hardwareNotchHeight + 16, 48)
        return CGSize(width: w, height: h)
    }

    private func resizePanelImmediately(to size: CGSize) {
        guard let panel else { return }
        let target = frameFor(canvasSize: size)
        if panel.frame != target {
            panel.setFrame(target, display: false, animate: false)
        }
    }

    private func setupStatusBarItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "NotchPulse")
            button.image?.isTemplate = true
        }

        let menu = NSMenu()
        let toggleItem = NSMenuItem(title: "展开 / 收起悬浮岛（⌥Space）", action: #selector(menuToggleIsland), keyEquivalent: "i")
        toggleItem.target = self
        menu.addItem(toggleItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 NotchPulse", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
    }

    private func setupGlobalHotKey() {
        HotKeyService.shared.registerOptionSpace { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if self.state.isExpanded {
                    self.collapse(forceUnpin: true)
                } else {
                    self.expand(pin: true, focusKeyboard: true)
                }
            }
        }
    }

    // MARK: - Global Mouse Tracking & Keyboard Shortcuts

    private func setupMouseAndKeyMonitors() {
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { [weak self] _ in
            Task { @MainActor in
                self?.evaluateMousePosition(NSEvent.mouseLocation)
            }
        }

        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            Task { @MainActor in
                self?.evaluateMousePosition(NSEvent.mouseLocation)
            }
            return event
        }

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.state.isExpanded else { return }
                let loc = NSEvent.mouseLocation
                let hit = self.interactiveHitRect(expanded: true)
                if !hit.contains(loc) && !self.state.isPinned {
                    self.collapse(forceUnpin: false)
                }
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.state.isExpanded else { return event }
            switch event.keyCode {
            case 36, 76: // Return / Enter
                if self.state.activeApproval != nil && !self.state.showSettings {
                    self.state.resolveActiveApproval(.allow)
                    return nil
                }
            case 53: // Escape
                if self.state.showSettings || self.state.showUsageDetail {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        self.state.showSettings = false
                        self.state.showUsageDetail = false
                    }
                    return nil
                } else if self.state.activeApproval != nil {
                    self.state.resolveActiveApproval(.deny)
                    return nil
                } else {
                    self.collapse(forceUnpin: true)
                    return nil
                }
            case 123: // Left arrow
                if self.state.pendingApprovals.count > 1 {
                    self.state.selectNextApproval(delta: -1)
                    return nil
                }
            case 124: // Right arrow
                if self.state.pendingApprovals.count > 1 {
                    self.state.selectNextApproval(delta: 1)
                    return nil
                }
            default:
                break
            }
            return event
        }
    }

    private func evaluateMousePosition(_ mouseLocation: NSPoint) {
        if state.isExpanded {
            let expandedZone = interactiveHitRect(expanded: true)
            if expandedZone.contains(mouseLocation) {
                // Human entered the island -> cancel any 10s auto-refold timer and let normal hover control it
                cancelAutoExpandTimer()
                collapseGraceTask?.cancel()
                collapseGraceTask = nil
                if !state.pendingApprovals.isEmpty, panel?.isKeyWindow == false {
                    panel?.makeKey()
                }
            } else {
                // While a 10s event auto-expand countdown is actively running, let the 10s timer own the refold
                guard autoExpandTimer == nil else { return }
                guard !state.isPinned, !state.showSettings, !state.showUsageDetail else { return }
                if collapseGraceTask == nil {
                    let delaySec = max(0.10, state.hoverCollapseDelayMs / 1000.0)
                    let task = DispatchWorkItem { [weak self] in
                        Task { @MainActor in
                            guard let self else { return }
                            self.collapseGraceTask = nil
                            guard self.autoExpandTimer == nil else { return }
                            let stillOutside = !self.interactiveHitRect(expanded: true).contains(NSEvent.mouseLocation)
                            if stillOutside && !self.state.isPinned && !self.state.showSettings && !self.state.showUsageDetail {
                                self.collapse(forceUnpin: false)
                            }
                        }
                    }
                    collapseGraceTask = task
                    DispatchQueue.main.asyncAfter(deadline: .now() + delaySec, execute: task)
                }
            }
        } else {
            let triggerZone = interactiveHitRect(expanded: false)
            if triggerZone.contains(mouseLocation) {
                if expandIntentTask == nil {
                    let delaySec = max(0.02, state.hoverExpandDelayMs / 1000.0)
                    let task = DispatchWorkItem { [weak self] in
                        Task { @MainActor in
                            guard let self else { return }
                            self.expandIntentTask = nil
                            if self.interactiveHitRect(expanded: false).contains(NSEvent.mouseLocation) {
                                self.expand(pin: false, focusKeyboard: !self.state.pendingApprovals.isEmpty)
                            }
                        }
                    }
                    expandIntentTask = task
                    DispatchQueue.main.asyncAfter(deadline: .now() + delaySec, execute: task)
                }
            } else {
                expandIntentTask?.cancel()
                expandIntentTask = nil
            }
        }
    }

    // MARK: - Smooth Expand / 10s Auto-Refold / Collapse Choreography

    func expand(pin: Bool, focusKeyboard: Bool = false, playExpandSound: Bool = true) {
        collapseGraceTask?.cancel()
        collapseGraceTask = nil
        shrinkFrameTask?.cancel()
        shrinkFrameTask = nil

        let wasExpanded = state.isExpanded
        if pin {
            cancelAutoExpandTimer()
            state.isPinned = true
        }

        resizePanelImmediately(to: expandedCanvasSize)
        panel?.orderFrontRegardless()
        if focusKeyboard {
            panel?.makeKey()
        }

        if playExpandSound && !wasExpanded && state.soundEnabled {
            SoundService.shared.playExpand()
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            withAnimation(.spring(response: 0.31, dampingFraction: 0.84)) {
                self.state.isExpanded = true
            }
        }
    }

    func collapse(forceUnpin: Bool) {
        cancelAutoExpandTimer()
        expandIntentTask?.cancel()
        expandIntentTask = nil
        collapseGraceTask?.cancel()
        collapseGraceTask = nil
        shrinkFrameTask?.cancel()

        let wasExpanded = state.isExpanded
        if forceUnpin {
            state.isPinned = false
        }
        state.showSettings = false
        state.showUsageDetail = false

        if wasExpanded && state.soundEnabled {
            SoundService.shared.playCollapse()
        }

        withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) {
            state.isExpanded = false
        }

        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.shrinkFrameTask = nil
                guard !self.state.isExpanded else { return }
                self.resizePanelImmediately(to: self.compactCanvasSize())
            }
        }
        shrinkFrameTask = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36, execute: work)
    }

    /// Expands the notch for `duration` seconds (default 10s) when a session needs human action or finishes.
    /// If the human does not hover/interact within 10s, smoothly refolds back into the notch.
    func autoExpandForEvent(duration: TimeInterval = 10.0) {
        cancelAutoExpandTimer()
        // Do NOT play expand micro-tick here so the Completion / Waiting chime plays solo & crisp
        expand(pin: false, focusKeyboard: !state.pendingApprovals.isEmpty, playExpandSound: false)

        // If cursor is already inside the island, don't auto-refold out from under them
        if interactiveHitRect(expanded: true).contains(NSEvent.mouseLocation) || state.isPinned {
            return
        }

        autoExpandDuration = max(2.0, duration)
        autoExpandDeadline = Date().addingTimeInterval(autoExpandDuration)
        state.autoCollapseProgress = 1.0

        autoExpandTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                guard let deadline = self.autoExpandDeadline else {
                    self.cancelAutoExpandTimer()
                    return
                }
                let remaining = deadline.timeIntervalSinceNow
                if remaining <= 0 {
                    self.cancelAutoExpandTimer()
                    let hovering = self.interactiveHitRect(expanded: true).contains(NSEvent.mouseLocation)
                    if !hovering && !self.state.isPinned && !self.state.showSettings {
                        self.collapse(forceUnpin: false)
                    }
                } else {
                    self.state.autoCollapseProgress = max(0, min(1, remaining / self.autoExpandDuration))
                }
            }
        }
    }

    private func cancelAutoExpandTimer() {
        autoExpandTimer?.invalidate()
        autoExpandTimer = nil
        autoExpandDeadline = nil
        if state.autoCollapseProgress != nil {
            state.autoCollapseProgress = nil
        }
    }

    private func observeState() {
        state.$isExpanded
            .removeDuplicates()
            .sink { [weak self] expanded in
                guard let self else { return }
                if expanded {
                    self.shrinkFrameTask?.cancel()
                    self.resizePanelImmediately(to: self.expandedCanvasSize)
                }
            }
            .store(in: &cancellables)
    }

    private func observeScreenAndSpaceChanges() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.reanchorAndBringToFront()
            }
        }

        let wsCenter = NSWorkspace.shared.notificationCenter
        for name in [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didWakeNotification,
            NSWorkspace.didActivateApplicationNotification
        ] {
            wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.ensurePanelVisible()
                }
            }
        }
    }

    private func startVisibilityWatchdog() {
        visibilityWatchdog = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.ensurePanelVisible()
            }
        }
    }

    private func reanchorAndBringToFront() {
        detectNotchGeometry()
        let size = state.isExpanded ? expandedCanvasSize : compactCanvasSize()
        resizePanelImmediately(to: size)
        ensurePanelVisible()
    }

    private func ensurePanelVisible() {
        guard let panel else { return }
        if !panel.isVisible {
            panel.orderFrontRegardless()
        } else {
            // Re-assert level above menu bar after space/fullscreen switches
            panel.orderFrontRegardless()
        }
    }

    // MARK: - Menu Actions

    @objc private func menuToggleIsland() {
        if state.isExpanded {
            collapse(forceUnpin: true)
        } else {
            expand(pin: true, focusKeyboard: true)
        }
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
