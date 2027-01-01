import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?

    let capture = CaptureController()
    private let hotkey = HotKey()
    private let settings = SettingsWindow()
    private var onboarding: OnboardingWindow?
    private var panel: MainWindowController?
    private var openedByURL = false
    private var updateTimer: Timer?

    func applicationWillFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        Prefs.registerDefaults()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        // ⌘, abre Ajustes siempre que Upload-it esté delante, aunque la zona de captura tenga el teclado.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, e.charactersIgnoringModifiers == "," {
                self?.showSettings()
                return nil
            }
            return e
        }
        HotKey.action = { [weak self] in self?.capture.hotkey() }
        hotkey.apply(Prefs.shortcut)
        NotificationCenter.default.addObserver(forName: .uploaditShortcutChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.hotkey.apply(Prefs.shortcut) }
        }
        Updater.shared.onChange = { [weak self] in self?.capture.updatesChanged() }
        if Prefs.autoUpdate { Task { await Updater.shared.check(silent: true) } }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in
            Task { @MainActor in if Prefs.autoUpdate { await Updater.shared.check(silent: true) } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, !self.openedByURL else { return }
            if Prefs.onboarded { self.capture.showTool() } else { self.showOnboarding() }
        }
    }

    /// uploadit://panel · uploadit://clip · uploadit://record (los usa el dispositivo de Ableton).
    func application(_ application: NSApplication, open urls: [URL]) {
        openedByURL = true
        for u in urls {
            switch u.host {
            case "panel": showPanel(path: "")
            case "clip": showPanel(path: "clip")
            default: if Prefs.onboarded { capture.showTool() } else { showOnboarding() }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Volver a la app te deja donde estabas. La herramienta solo sale si no había nada abierto.
        if onboarding != nil { onboarding?.show() }
        else if settings.isOpen { settings.show() }
        else if panel?.isOpen == true { panel?.bringBack() }
        else if capture.state == .idle { capture.showTool() }
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: ventanas

    func showPanel(path: String) {
        capture.closeTool()
        if panel == nil { panel = MainWindowController() }
        panel?.show(path: path)
    }

    func hidePanel() { panel?.zoom(false); panel?.window?.orderOut(nil) }
    func zoomPanel(_ on: Bool) { panel?.zoom(on) }
    func dragTake(path: String, n: Int) { panel?.dragTake(path: path, n: n) }

    // Lo que se abre encima de la zona de captura la cierra antes, para que no quede tapado.
    func showSettings() { capture.closeTool(); settings.show() }

    func showOnboarding() {
        capture.closeTool()
        let o = OnboardingWindow()
        o.onClose = { [weak self] in
            self?.onboarding = nil
            self?.capture.showTool()
        }
        onboarding = o
        o.show()
    }

    @objc func openSettingsMenu(_ sender: Any?) { showSettings() }
    @objc func openPanelMenu(_ sender: Any?) { showPanel(path: "") }
    @objc func newClipMenu(_ sender: Any?) { capture.showTool() }
    @objc func guideMenu(_ sender: Any?) { showOnboarding() }
    @objc func reloadPage(_ sender: Any?) { panel?.reload() }

    // MARK: menús de la app

    private func buildMenu() {
        let bar = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Acerca de Upload-it", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Ajustes…", action: #selector(openSettingsMenu(_:)), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "Cómo se usa", action: #selector(guideMenu(_:)), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Ocultar Upload-it", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Salir de Upload-it", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        bar.addItem(appItem)

        let fileItem = NSMenuItem()
        let file = NSMenu(title: "Archivo")
        file.addItem(withTitle: "Nuevo clip", action: #selector(newClipMenu(_:)), keyEquivalent: "n").target = self
        file.addItem(withTitle: "Panel de publicación", action: #selector(openPanelMenu(_:)), keyEquivalent: "p").target = self
        fileItem.submenu = file
        bar.addItem(fileItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edición")
        edit.addItem(withTitle: "Deshacer", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Rehacer", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cortar", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copiar", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Pegar", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Seleccionar todo", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        bar.addItem(editItem)

        let viewItem = NSMenuItem()
        let view = NSMenu(title: "Visualización")
        view.addItem(withTitle: "Recargar el panel", action: #selector(reloadPage(_:)), keyEquivalent: "r").target = self
        viewItem.submenu = view
        bar.addItem(viewItem)

        let winItem = NSMenuItem()
        let win = NSMenu(title: "Ventana")
        win.addItem(withTitle: "Minimizar", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Cerrar", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winItem.submenu = win
        bar.addItem(winItem)
        NSApp.windowsMenu = win

        NSApp.mainMenu = bar
    }
}

struct AppError: Error, LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
    }
    static func with(id: CGDirectDisplayID) -> NSScreen? {
        screens.first { $0.displayID == id } ?? NSScreen.main
    }
}

/// Trae Ableton Live al frente si está abierto.
@MainActor @discardableResult
func focusAbleton() -> Bool {
    guard let live = NSWorkspace.shared.runningApplications.first(where: { ($0.bundleIdentifier ?? "").hasPrefix("com.ableton.live") }) else { return false }
    live.activate(options: [.activateAllWindows])
    return true
}

/// Trae Upload-it al frente (la forma antigua ya no siempre funciona en macOS nuevos).
@MainActor
func activateApp() {
    NSRunningApplication.current.activate(options: [.activateAllWindows])
    NSApp.activate()
}
