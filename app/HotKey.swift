import Carbon

/// Atajo de teclado global (funciona aunque Upload-it no esté delante).
final class HotKey {
    static var action: (() -> Void)?                          // el de grabar
    private static var actions: [UInt32: () -> Void] = [:]
    private static var listening = false
    private var ref: EventHotKeyRef?
    private let id: UInt32

    init(id: UInt32 = 1) { self.id = id }

    func apply(_ name: String) {
        unregister()
        switch name {
        case "cmdShift6": register(key: kVK_ANSI_6, mods: cmdKey | shiftKey) { HotKey.action?() }
        case "ctrlOptCmdU": register(key: kVK_ANSI_U, mods: controlKey | optionKey | cmdKey) { HotKey.action?() }
        default: break
        }
    }

    func register(key: Int, mods: Int, action: @escaping () -> Void) {
        unregister()
        HotKey.listen()
        HotKey.actions[id] = action
        let hotKeyID = EventHotKeyID(signature: OSType(0x5550_4954), id: id) // "UPIT"
        RegisterEventHotKey(UInt32(key), UInt32(mods), hotKeyID, GetApplicationEventTarget(), 0, &ref)
    }

    func unregister() {
        if let r = ref { UnregisterEventHotKey(r); ref = nil }
        HotKey.actions[id] = nil
    }

    /// Un solo receptor para todos los atajos; cada uno se distingue por su número.
    private static func listen() {
        guard !listening else { return }
        listening = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var pressed = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &pressed)
            let id = pressed.id
            DispatchQueue.main.async { HotKey.actions[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
