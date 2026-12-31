import Carbon

/// Atajo de teclado global (funciona aunque Upload-it no esté delante).
final class HotKey {
    static var action: (() -> Void)?
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?

    func apply(_ name: String) {
        unregister()
        let combo: (UInt32, UInt32)?
        switch name {
        case "cmdShift6": combo = (UInt32(kVK_ANSI_6), UInt32(cmdKey | shiftKey))
        case "ctrlOptCmdU": combo = (UInt32(kVK_ANSI_U), UInt32(controlKey | optionKey | cmdKey))
        default: combo = nil
        }
        guard let (key, mods) = combo else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.action?() }
            return noErr
        }, 1, &spec, nil, &handler)
        let id = EventHotKeyID(signature: OSType(0x5550_4954), id: 1) // "UPIT"
        RegisterEventHotKey(key, mods, id, GetApplicationEventTarget(), 0, &ref)
    }

    func unregister() {
        if let r = ref { UnregisterEventHotKey(r); ref = nil }
        if let h = handler { RemoveEventHandler(h); handler = nil }
    }
}
