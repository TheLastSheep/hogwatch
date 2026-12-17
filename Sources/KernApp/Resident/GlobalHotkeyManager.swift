import Carbon
import Foundation

@MainActor
public final class GlobalHotkeyManager {
    private static let signature: OSType = 0x4B524E44 // 'KRND'
    private static let hotkeyIDValue: UInt32 = 1

    nonisolated(unsafe) private var hotKeyRef: EventHotKeyRef?
    nonisolated(unsafe) private var eventHandlerRef: EventHandlerRef?
    private var onTrigger: (@MainActor () -> Void)?

    public init() {}

    deinit {
        removeCarbonResources()
    }

    /// Registers global `⌃⌥⎋` (Control + Option + Escape) hotkey.
    public func register(onTrigger: @escaping @MainActor () -> Void) {
        self.onTrigger = onTrigger
        if hotKeyRef != nil && eventHandlerRef != nil {
            return
        }
        unregister()
        self.onTrigger = onTrigger

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        var handler: EventHandlerRef?

        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                var hotkeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotkeyID
                )
                guard status == noErr, hotkeyID.signature == GlobalHotkeyManager.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor [weak manager] in
                    manager?.onTrigger?()
                }
                return noErr
            },
            1,
            &eventSpec,
            userData,
            &handler
        )

        guard installStatus == noErr else { return }
        self.eventHandlerRef = handler

        let hkID = EventHotKeyID(signature: Self.signature, id: Self.hotkeyIDValue)
        let modifiers = UInt32(controlKey | optionKey)
        let keyCode = UInt32(kVK_Escape)
        var ref: EventHotKeyRef?
        if RegisterEventHotKey(keyCode, modifiers, hkID, GetApplicationEventTarget(), 0, &ref) == noErr {
            self.hotKeyRef = ref
        } else {
            unregister()
        }
    }

    public func unregister() {
        removeCarbonResources()
        onTrigger = nil
    }

    nonisolated private func removeCarbonResources() {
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
