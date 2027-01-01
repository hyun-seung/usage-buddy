import AppKit
import Carbon.HIToolbox
import Combine

// Register only the requested chord. No keyboard monitoring or Accessibility access.
@MainActor
final class SummaryShortcutController: ObservableObject {
    @Published private(set) var failed = false
    @Published var automaticStyle: MenuBarStyle = .compact
    private var registration: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var observation: AnyCancellable?
    private var action: (() -> Void)?
    private var serial: UInt32 = 0
    private static let signature: OSType = 0x55424459 // UBDY

    func start(store: UsageStore, action: @escaping () -> Void) {
        self.action = action
        observation = store.$preferences.map(\.summaryShortcut).removeDuplicates().sink { [weak self] shortcut in
            self?.register(shortcut)
        }
    }

    private func register(_ shortcut: SummaryShortcut) {
        if let registration { UnregisterEventHotKey(registration) }
        registration = nil
        serial &+= 1
        failed = false
        guard shortcut != .off else { return }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var key = EventHotKeyID()
                let read = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                             nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
                guard read == noErr else { return OSStatus(eventNotHandledErr) }
                let owner = Unmanaged<SummaryShortcutController>.fromOpaque(context).takeUnretainedValue()
                return MainActor.assumeIsolated {
                    guard key.signature == SummaryShortcutController.signature, key.id == owner.serial, owner.registration != nil else {
                        return OSStatus(eventNotHandledErr)
                    }
                    owner.action?()
                    return noErr
                }
            }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard status == noErr else { failed = true; return }
        }
        let modifiers = optionKey | (shortcut == .controlOptionU ? controlKey : 0)
        let key = EventHotKeyID(signature: Self.signature, id: serial)
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_U), UInt32(modifiers), key,
                                         GetApplicationEventTarget(), 0, &registration)
        failed = status != noErr
    }

    func stop() {
        observation?.cancel()
        if let registration { UnregisterEventHotKey(registration) }
        if let handler { RemoveEventHandler(handler) }
        registration = nil
        handler = nil
        action = nil
    }
}
