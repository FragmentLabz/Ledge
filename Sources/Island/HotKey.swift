import Carbon.HIToolbox
import Foundation

/// A global keyboard shortcut that works whatever app you're in.
///
/// Uses the old Carbon "hot key" API. It's ancient, but it's still the only way to
/// get a global shortcut WITHOUT asking for Accessibility permission (which would
/// let an app read every key you type - too much to ask for one shortcut).
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    /// ⌃⌥I by default ("I" for Island).
    init?(keyCode: UInt32 = UInt32(kVK_ANSI_I), modifiers: UInt32 = UInt32(controlKey | optionKey), action: @escaping () -> Void) {
        self.action = action

        // Carbon is a C API: like the battery callback, we hand it `self` as a raw pointer.
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return 0 }
            Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue().action()
            return 0
        }, 1, &eventType, pointer, &handlerRef)
        guard installed == 0 else { return nil }

        let id = EventHotKeyID(signature: OSType(0x4953_4C44), id: 1) // "ISLD"
        let registered = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
        guard registered == 0 else { return nil }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
