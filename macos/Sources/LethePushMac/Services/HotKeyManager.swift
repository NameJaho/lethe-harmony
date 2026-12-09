import AppKit
import Carbon

enum HotKeyShortcut: String, CaseIterable, Identifiable {
    case commandShiftP, commandOptionP, commandShiftL, commandOptionL

    var id: Self { self }

    var label: String {
        switch self {
        case .commandShiftP: "⌘⇧P"
        case .commandOptionP: "⌘⌥P"
        case .commandShiftL: "⌘⇧L"
        case .commandOptionL: "⌘⌥L"
        }
    }

    var keyCode: UInt32 {
        switch self {
        case .commandShiftP, .commandOptionP: UInt32(kVK_ANSI_P)
        case .commandShiftL, .commandOptionL: UInt32(kVK_ANSI_L)
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .commandShiftP, .commandShiftL: UInt32(cmdKey | shiftKey)
        case .commandOptionP, .commandOptionL: UInt32(cmdKey | optionKey)
        }
    }
}

@MainActor
final class HotKeyManager {
    private static let signature: OSType = 0x4C545050
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void

    init(action: @escaping () -> Void) {
        self.action = action
    }

    func configure(_ shortcut: HotKeyShortcut?) -> OSStatus {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            self.hotKey = nil
        }
        guard let shortcut else { return noErr }
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), Self.handleEvent, 1, &event,
                                             Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { return status }
        }
        return RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers,
                                   EventHotKeyID(signature: Self.signature, id: 1),
                                   GetApplicationEventTarget(), 0, &hotKey)
    }

    func stop() {
        _ = configure(nil)
        if let handler {
            RemoveEventHandler(handler)
            self.handler = nil
        }
    }

    private nonisolated static let handleEvent: EventHandlerUPP = { _, event, pointer in
        guard let event, let pointer else { return OSStatus(eventNotHandledErr) }
        var hotKey = EventHotKeyID()
        let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                       nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
        guard status == noErr, hotKey.signature == 0x4C545050, hotKey.id == 1 else {
            return OSStatus(eventNotHandledErr)
        }
        let manager = Unmanaged<HotKeyManager>.fromOpaque(pointer).takeUnretainedValue()
        Task { @MainActor in manager.action() }
        return noErr
    }
}
