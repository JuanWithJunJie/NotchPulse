import Carbon
import Foundation

/// Zero-permission system-wide hotkey listener using Carbon RegisterEventHotKey.
/// Default shortcut: Option + Space (⌥Space) to toggle NotchPulse from any app.
final class HotKeyService {
    static let shared = HotKeyService()

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var callback: (() -> Void)?

    private init() {}

    var isRegistered: Bool { hotKeyRef != nil }

    func registerOptionSpace(onTrigger: @escaping () -> Void) {
        unregister()
        self.callback = onTrigger

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let handler: EventHandlerUPP = { _, _, _ in
            DispatchQueue.main.async {
                HotKeyService.shared.callback?()
            }
            return noErr
        }

        guard InstallEventHandler(
            GetApplicationEventTarget(),
            handler,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        ) == noErr else {
            unregister()
            return
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x4E504C53), id: 1) // "NPLS"
        // KeyCode 49 = Space, optionKey = ⌥
        let result = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        if result != noErr { unregister() }
    }

    func unregister() {
        callback = nil
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }
}
