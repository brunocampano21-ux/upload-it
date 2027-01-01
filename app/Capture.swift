import AppKit

/// La herramienta de captura: mini barra como la de Mayús+Cmd+5, zona sobre la pantalla,
/// cuenta atrás, grabación con su pastilla de «Parar», y entrega del clip al panel para publicarlo.
@MainActor
final class CaptureController: NSObject {
    enum State { case idle, choosing, recording, finishing }
    private(set) var state: State = .idle

    private var overlays: [(window: NSWindow, view: SelectionView)] = []
    private var toolbar: FloatingPanel?
    private var layoutButtons: [NSButton] = []
    private var optionsButton: NSButton?
    private var formatButton: NSButton?
    private var previewButton: NSButton?
    private let preview = PreviewController()
    private var pill: FloatingPanel?
    private var pillTime: NSTextField?
    private var pillTimer: Timer?
    private let frame = FrameOverlay()
    private let recorder = Recorder()
    private var startedAt = Date()
    private var watch: Timer?
    private var layout = Prefs.layout
    private var memeUsed = ""
    private var memeWindow: MemeWindow?
    private var micWindow: MicWindow?
    private let bubble = CameraBubble()

    // MARK: entrada

    func hotkey() {
        switch state {
        case .idle: showTool()
        case .choosing: record()
        case .recording: Task { await finish() }
        case .finishing: break
        }
    }

    func showTool() {
        guard state == .idle else { return }
        state = .choosing
        layout = Prefs.layout
        AppDelegate.shared?.hidePanel()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.buildTool() }
    }

    func closeTool() {
        memeWindow?.onClose = nil
        memeWindow?.close()
        memeWindow = nil
        micWindow?.onClose = nil
        micWindow?.close()
        micWindow = nil
        overlays.forEach { $0.window.orderOut(nil) }
        overlays.removeAll()
        toolbar?.orderOut(nil)
        toolbar = nil
        toolbarHidden = false
        preview.hide()
        if state == .choosing { state = .idle }
    }

    // MARK: construir la herramienta

    private func buildTool() {
        guard state == .choosing else { return }
        let aspect = CGFloat(Prefs.aspect(for: layout))
        let last = Prefs.lastZone
        for screen in NSScreen.screens {
            let w = KeyableWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.isReleasedWhenClosed = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            w.ignoresMouseEvents = false          // que ningún clic se escape a la ventana de debajo
            w.acceptsMouseMovedEvents = true
            let v = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            v.displayID = screen.displayID
            v.aspect = aspect
            v.onBegin = { [weak self, weak v] in self?.overlays.filter { $0.view !== v }.forEach { $0.view.selection = nil } }
            v.onChange = { [weak self] in self?.placeToolbar() }
            v.onEnter = { [weak self] in self?.record() }
            v.onEscape = { [weak self] in self?.closeTool() }
            v.onDrag = { [weak self] p in self?.dodgeToolbar(cursor: p) }
            v.onDragEnd = { [weak self] in self?.setToolbarHidden(false) }
            v.onToolbarClick = { [weak self] p in self?.clickToolbar(at: p) ?? false }
            v.toolbarFrame = { [weak self] in self?.toolbar?.isVisible == true && (self?.toolbar?.alphaValue ?? 0) > 0.5 ? self?.toolbar?.frame : nil }
            w.contentView = v
            w.setFrame(screen.frame, display: true)
            overlays.append((w, v))
        }
        // Recupera la última zona, o propone una centrada en la pantalla principal.
        let target = overlays.first { $0.view.displayID == last?.display } ?? overlays.first { $0.view.displayID == CGMainDisplayID() } ?? overlays.first
        if let t = target {
            let b = t.view.bounds
            if let z = last?.crop, last?.display == t.view.displayID {
                t.view.selection = NSRect(x: z.minX * b.width, y: (1 - z.minY - z.height) * b.height, width: z.width * b.width, height: z.height * b.height)
                t.view.refit()
            } else {
                let out = Prefs.outSize
                let w = min(b.width * 0.9, b.height * 0.72 * CGFloat(out.w) / CGFloat(out.h)), h = w / aspect
                t.view.selection = NSRect(x: (b.width - w) / 2, y: (b.height - h) / 2, width: w, height: h)
            }
        }
        overlays.forEach { $0.window.orderFrontRegardless() }
        buildToolbar()
        if Prefs.preview { showPreview() }
        activateApp()
        target?.window.makeKey()
        toolbar?.orderFrontRegardless()
        target?.window.makeFirstResponder(target?.view)
    }

    private func buildToolbar() {
        let close = ToolButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Cerrar") ?? NSImage(),
                             target: self, action: #selector(closePressed))
        close.isBordered = false
        close.contentTintColor = NSColor(white: 1, alpha: 0.55)
        close.toolTip = "Cerrar (Esc)"

        layoutButtons = Prefs.layouts.map { item in
            let b = ToolButton(image: ToolIcons.layout(item.0), target: self, action: #selector(layoutPressed(_:)))
            b.isBordered = false
            b.identifier = NSUserInterfaceItemIdentifier(item.0)
            b.toolTip = item.1
            b.wantsLayer = true
            b.layer?.cornerRadius = 7
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: 46).isActive = true
            b.heightAnchor.constraint(equalToConstant: 34).isActive = true
            return b
        }
        refreshLayoutButtons()

        let sizeButton = ToolButton(title: Prefs.formatLabel + "  ⌄", target: self, action: #selector(formatPressed(_:)))
        sizeButton.isBordered = false
        sizeButton.contentTintColor = .white
        sizeButton.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        sizeButton.toolTip = "Tamaño del vídeo"
        formatButton = sizeButton

        let eye = ToolButton(image: NSImage(), target: self, action: #selector(togglePreview))
        eye.isBordered = false
        eye.wantsLayer = true
        eye.layer?.cornerRadius = 7
        eye.translatesAutoresizingMaskIntoConstraints = false
        eye.widthAnchor.constraint(equalToConstant: 36).isActive = true
        eye.heightAnchor.constraint(equalToConstant: 34).isActive = true
        previewButton = eye
        refreshPreviewButton()

        let options = ToolButton(title: "Opciones  ⌄", target: self, action: #selector(optionsPressed(_:)))
        options.isBordered = false
        options.contentTintColor = .white
        options.font = .systemFont(ofSize: 13, weight: .medium)
        optionsButton = options
        refreshOptionsTitle()

        // Dibujado a mano: el botón del sistema se ve gris cuando la mini barra no tiene el teclado.
        let record = ToolButton(title: "Grabar", target: self, action: #selector(recordPressed))
        record.isBordered = false
        record.wantsLayer = true
        record.layer?.backgroundColor = NSColor.systemBlue.cgColor
        record.layer?.cornerRadius = 7
        record.attributedTitle = NSAttributedString(string: "Grabar", attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.white])
        record.translatesAutoresizingMaskIntoConstraints = false
        record.widthAnchor.constraint(equalToConstant: 96).isActive = true
        record.heightAnchor.constraint(equalToConstant: 30).isActive = true

        let stack = NSStackView(views: [close, toolDivider()] + layoutButtons + [toolDivider(), sizeButton, eye, toolDivider(), options, record])
        stack.orientation = .horizontal
        stack.spacing = 10
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 9, left: 12, bottom: 9, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let bg = hudBackground(radius: 14)
        bg.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: bg.leadingAnchor), stack.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            stack.topAnchor.constraint(equalTo: bg.topAnchor), stack.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
        ])
        let size = stack.fittingSize
        let panel = FloatingPanel(size: size)
        bg.frame = NSRect(origin: .zero, size: size)
        panel.contentView = bg
        toolbar = panel
        placeToolbar()
        panel.orderFrontRegardless()
    }

    /// La barra va abajo y centrada en la pantalla donde está la zona, como la de macOS.
    private func placeToolbar() {
        guard let panel = toolbar else { return }
        let active = overlays.first { $0.view.selection != nil }?.window.screen ?? NSScreen.main
        guard let f = active?.visibleFrame else { return }
        let s = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: f.midX - s.width / 2, y: f.minY + 46))
    }

    /// Pulsa el botón de la mini barra que hay en ese punto de la pantalla.
    private func clickToolbar(at screenPoint: NSPoint) -> Bool {
        guard let t = toolbar, let content = t.contentView else { return false }
        let inWindow = t.convertPoint(fromScreen: screenPoint)
        var v = content.hitTest(content.superview?.convert(inWindow, from: nil) ?? inWindow)
        while let view = v, !(view is NSButton) { v = view.superview }
        guard let button = v as? NSButton else { return false }
        button.performClick(nil)
        return true
    }

    /// Si al arrastrar la zona el cursor pasa por la mini barra, la barra se desvanece; vuelve al alejarse o al soltar.
    private var toolbarHidden = false
    private func dodgeToolbar(cursor p: NSPoint) {
        guard let f = toolbar?.frame else { return }
        setToolbarHidden(f.insetBy(dx: -30, dy: -30).contains(p))
    }

    private func setToolbarHidden(_ hide: Bool) {
        guard let t = toolbar, hide != toolbarHidden else { return }
        toolbarHidden = hide
        t.ignoresMouseEvents = hide
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = hide ? 0.18 : 0.25
            t.animator().alphaValue = hide ? 0 : 1
        }
    }

    private func refreshLayoutButtons() {
        for b in layoutButtons {
            let on = b.identifier?.rawValue == layout
            b.layer?.backgroundColor = on ? NSColor(white: 1, alpha: 0.16).cgColor : NSColor.clear.cgColor
            b.contentTintColor = on ? .white : NSColor(white: 1, alpha: 0.7)
        }
    }

    // MARK: vista previa

    @objc private func togglePreview() {
        Prefs.preview = !Prefs.preview
        refreshPreviewButton()
        if Prefs.preview { showPreview() } else { preview.hide() }
    }

    private func refreshPreviewButton() {
        let on = Prefs.preview
        previewButton?.image = NSImage(systemSymbolName: on ? "eye" : "eye.slash", accessibilityDescription: "Vista previa")
        previewButton?.contentTintColor = on ? .white : NSColor(white: 1, alpha: 0.6)
        previewButton?.layer?.backgroundColor = on ? NSColor(white: 1, alpha: 0.16).cgColor : NSColor.clear.cgColor
        previewButton?.toolTip = on ? "Quitar la vista previa" : "Ver cómo quedará"
    }

    private func showPreview() {
        preview.show { [weak self] in
            guard let self, let sel = self.overlays.first(where: { $0.view.selection != nil }), let s = sel.view.selection,
                  let screen = sel.window.screen, s.width > 1, s.height > 1 else { return nil }
            let b = sel.view.bounds
            let crop = CGRect(x: s.minX / b.width, y: (b.height - s.maxY) / b.height, width: s.width / b.width, height: s.height / b.height)
            let frame = NSRect(x: screen.frame.minX + s.minX, y: screen.frame.minY + s.minY, width: s.width, height: s.height)
            return .init(display: sel.view.displayID, crop: crop, screen: screen, frame: frame)
        }
    }

    private func refreshOptionsTitle() {
        optionsButton?.title = Updater.shared.available != nil ? "Opciones  •  ⌄" : "Opciones  ⌄"
    }

    // MARK: acciones de la barra

    @objc private func closePressed() { closeTool() }
    @objc private func recordPressed() { record() }

    @objc private func layoutPressed(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        layout = id
        Prefs.layout = id
        refreshLayoutButtons()
        for o in overlays { o.view.aspect = CGFloat(Prefs.aspect(for: id)); o.view.refitKeepingWidth() }
    }

    // MARK: tamaño del vídeo

    @objc private func formatPressed(_ sender: NSButton) {
        let m = NSMenu()
        m.autoenablesItems = false
        let head = m.addItem(withTitle: "Tamaño del vídeo", action: nil, keyEquivalent: "")
        head.isEnabled = false
        for f in Prefs.formats {
            let i = m.addItem(withTitle: f.name, action: #selector(pickFormat(_:)), keyEquivalent: "")
            i.target = self
            i.representedObject = f.id
            i.state = Prefs.format == f.id ? .on : .off
            let s = Prefs.scaled(f.w, f.h)
            i.attributedTitle = twoLines("\(f.name)   \(s.w) × \(s.h)", f.info)
        }
        m.addItem(.separator())
        let c = m.addItem(withTitle: "Personalizado…", action: #selector(customFormat), keyEquivalent: "")
        c.target = self
        c.state = Prefs.format == "custom" ? .on : .off
        c.attributedTitle = twoLines(Prefs.format == "custom" ? "Personalizado   \(Prefs.customW) × \(Prefs.customH)" : "Personalizado…",
                                     "Escribe el ancho y el alto que quieras.")
        m.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 6), in: sender)
    }

    private func twoLines(_ title: String, _ info: String) -> NSAttributedString {
        let s = NSMutableAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)])
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byWordWrapping
        s.append(NSAttributedString(string: "\n" + wrap(info, 46), attributes: [.font: NSFont.systemFont(ofSize: 11.5),
                                                                              .foregroundColor: NSColor.secondaryLabelColor,
                                                                              .paragraphStyle: p]))
        return s
    }

    /// Corta el texto en líneas para que el menú no se haga larguísimo.
    private func wrap(_ text: String, _ width: Int) -> String {
        var lines: [String] = [], line = ""
        for word in text.split(separator: " ") {
            if line.count + word.count + 1 > width, !line.isEmpty { lines.append(line); line = "" }
            line += (line.isEmpty ? "" : " ") + word
        }
        if !line.isEmpty { lines.append(line) }
        return lines.joined(separator: "\n")
    }

    @objc private func pickFormat(_ i: NSMenuItem) {
        Prefs.format = i.representedObject as? String ?? "9x16"
        let wide = Prefs.format == "16x9" || Prefs.format == "screen"
        let target = overlays.first { $0.view.selection != nil } ?? overlays.first
        if Prefs.format == "screen", let t = target { Prefs.fullDisplay = t.view.displayID }
        // En horizontal, una cámara arriba dejaría la pantalla en una franja: pasa a una esquina.
        if wide && layout == "arriba" {
            layout = "esquina"
            Prefs.layout = layout
            refreshLayoutButtons()
        }
        formatChanged()
        if wide, let t = target { fill(t.view) }
    }

    @objc private func customFormat() {
        let a = NSAlert()
        a.messageText = "Tamaño personalizado"
        a.informativeText = "Ancho y alto del vídeo en píxeles (entre 240 y 3840). Por ejemplo 1080 × 1920 es el de TikTok."
        let w = NSTextField(string: String(Prefs.customW)), h = NSTextField(string: String(Prefs.customH))
        for f in [w, h] { f.alignment = .center; f.translatesAutoresizingMaskIntoConstraints = false; f.widthAnchor.constraint(equalToConstant: 80).isActive = true }
        let row = NSStackView(views: [w, NSTextField(labelWithString: "×"), h])
        row.spacing = 8
        row.frame = NSRect(x: 0, y: 0, width: 200, height: 24)
        a.accessoryView = row
        a.addButton(withTitle: "Usar")
        a.addButton(withTitle: "Cancelar")
        a.window.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue)
        a.window.initialFirstResponder = w
        activateApp()
        overlays.forEach { $0.window.orderOut(nil) }
        toolbar?.orderOut(nil)
        preview.window?.orderOut(nil)
        let answer = a.runModal()
        preview.window?.orderFrontRegardless()
        overlays.forEach { $0.window.orderFrontRegardless() }
        toolbar?.orderFrontRegardless()
        overlays.first { $0.view.selection != nil }?.window.makeKey()
        guard answer == .alertFirstButtonReturn else { return }
        let W = Int(w.stringValue.filter(\.isNumber)) ?? 0, H = Int(h.stringValue.filter(\.isNumber)) ?? 0
        guard (240...3840).contains(W), (240...3840).contains(H) else { NSSound.beep(); return }
        Prefs.customW = W / 2 * 2
        Prefs.customH = H / 2 * 2
        Prefs.format = "custom"
        formatChanged()
    }

    /// El recuadro más grande que cabe en la pantalla con el formato elegido.
    private func fill(_ view: SelectionView) {
        let b = view.bounds
        var w = b.width, h = w / view.aspect
        if h > b.height { h = b.height; w = h * view.aspect }
        view.selection = NSRect(x: (b.width - w) / 2, y: (b.height - h) / 2, width: w, height: h)
        placeToolbar()
    }

    private func formatChanged() {
        formatButton?.title = Prefs.formatLabel + "  ⌄"
        for o in overlays { o.view.aspect = CGFloat(Prefs.aspect(for: layout)); o.view.refit(); o.view.needsDisplay = true }
        // La barra cambia de ancho: se vuelve a montar en su sitio.
        if let t = toolbar, let content = t.contentView, let stack = content.subviews.first {
            let size = stack.fittingSize
            t.setContentSize(size)
            content.frame = NSRect(origin: .zero, size: size)
            placeToolbar()
        }
    }

    @objc private func optionsPressed(_ sender: NSButton) {
        let m = NSMenu()
        m.autoenablesItems = false

        @discardableResult
        func item(_ menu: NSMenu, _ t: String, _ sel: Selector?, _ on: Bool = false, _ obj: Any? = nil, icon: String? = nil) -> NSMenuItem {
            let i = menu.addItem(withTitle: t, action: sel, keyEquivalent: "")
            i.target = self; i.state = on ? .on : .off; i.representedObject = obj
            if let icon { i.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil) }
            return i
        }
        /// Una fila que abre su propia lista, para que el menú principal sea corto.
        func submenu(_ t: String, on: Bool = false, icon: String? = nil) -> NSMenu {
            let parent = item(m, t, nil, on, icon: icon)
            let sub = NSMenu()
            sub.autoenablesItems = false
            parent.submenu = sub
            return sub
        }
        func header(_ t: String) { let i = m.addItem(withTitle: t, action: nil, keyEquivalent: ""); i.isEnabled = false }

        let meme = Prefs.meme
        let cameras = Recorder.cameras()
        let usingMeme = Prefs.camOn && !meme.isEmpty
        let usingCamera = Prefs.camOn && meme.isEmpty
        let currentCamera = Prefs.camID.isEmpty ? (cameras.first?["id"] as? String ?? "") : Prefs.camID

        header("Encima del vídeo")
        item(m, "Nada", #selector(pickCamera(_:)), !Prefs.camOn, "", icon: "nosign")

        let cam = submenu("Cámara", on: usingCamera, icon: "camera")
        for c in cameras {
            let id = c["id"] as? String ?? ""
            item(cam, c["name"] as? String ?? "Cámara", #selector(pickCamera(_:)), usingCamera && id == currentCamera, id)
        }

        item(m, "Meme…", #selector(chooseMeme), usingMeme, icon: "face.smiling")

        m.addItem(.separator())
        if layout == "esquina" && Prefs.camOn {
            let corner = submenu("Esquina", icon: "rectangle.inset.topright.filled")
            for c in Prefs.corners { item(corner, c.1, #selector(pickCorner(_:)), Prefs.corner == c.0, c.0) }
        }
        let sound = submenu("Sonido", icon: Prefs.audio == "none" ? "speaker.slash" : "speaker.wave.2")
        item(sound, "Máster de Ableton", #selector(pickAudio(_:)), Prefs.audio == "master", "master")
        item(sound, "Sin sonido", #selector(pickAudio(_:)), Prefs.audio == "none", "none")
        let micName = MicCapture.devices().first { $0.uniqueID == Prefs.micID }?.localizedName
        item(m, Prefs.mic ? "Micrófono: \(micName ?? "el del Mac")…" : "Micrófono…", #selector(chooseMic), Prefs.mic, icon: "mic")
        item(m, "Cuenta atrás de 3 segundos", #selector(toggleCountdown), Prefs.countdown, icon: "timer")
        let quality = submenu("Calidad: \(Prefs.res)p · \(Prefs.fps) fps", icon: "slider.horizontal.3")
        func group(_ title: String, _ key: String, _ options: [(Int, String)], _ current: Int) {
            if !quality.items.isEmpty { quality.addItem(.separator()) }
            quality.addItem(withTitle: title, action: nil, keyEquivalent: "").isEnabled = false
            for o in options { item(quality, o.1, #selector(pickQuality(_:)), o.0 == current, "\(key):\(o.0)") }
        }
        group("Resolución", "res", Prefs.resolutions, Prefs.res)
        group("Fotogramas", "fps", Prefs.frameRates, Prefs.fps)
        group("Bitrate", "mbps", Prefs.bitrates, Prefs.mbps)

        m.addItem(.separator())
        item(m, "Panel de publicación", #selector(openPanel), icon: "square.and.arrow.up")
        item(m, "Ajustes…", #selector(openSettings), icon: "gearshape")
        // Una versión nueva se ve a la primera; lo demás va dentro de «Más».
        if let u = Updater.shared.available {
            item(m, "Instalar la versión \(u.version)", #selector(installUpdate), icon: "arrow.down.circle")
        }
        item(m, "Cómo se usa (plugin en el Máster)", #selector(openGuide), icon: "questionmark.circle")
        let more = submenu("Más", icon: "ellipsis.circle")
        if Updater.shared.available == nil { item(more, "Buscar actualizaciones", #selector(checkUpdates)) }
        more.addItem(.separator())
        item(more, "Salir de Upload-it", #selector(quit))
        m.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 6), in: sender)
    }

    @objc private func pickCamera(_ i: NSMenuItem) {
        let id = i.representedObject as? String ?? ""
        Prefs.camOn = !id.isEmpty
        Prefs.meme = ""
        if !id.isEmpty { Prefs.camID = id }
        for o in overlays { o.view.aspect = CGFloat(Prefs.aspect(for: layout)); o.view.refitKeepingWidth() }
    }
    @objc private func chooseMeme() {
        guard memeWindow == nil else { return }
        overlays.forEach { $0.window.orderOut(nil) }
        toolbar?.orderOut(nil)
        preview.window?.orderOut(nil)
        let w = MemeWindow()
        w.onClose = { [weak self] picked in self?.memeClosed(picked: picked) }
        memeWindow = w
        w.show()
    }

    private func memeClosed(picked: Bool) {
        memeWindow = nil
        preview.window?.orderFrontRegardless()
        overlays.forEach { $0.window.orderFrontRegardless() }
        toolbar?.orderFrontRegardless()
        overlays.first { $0.view.selection != nil }?.window.makeKey()
        // En «solo pantalla» no habría dónde ponerlo.
        if picked && layout == "pantalla" {
            layout = "esquina"
            Prefs.layout = layout
            refreshLayoutButtons()
        }
        for o in overlays { o.view.aspect = CGFloat(Prefs.aspect(for: layout)); o.view.refitKeepingWidth() }
    }

    @objc private func pickCorner(_ i: NSMenuItem) { Prefs.d.set(i.representedObject as? String ?? "ad", forKey: "corner") }
    @objc private func chooseMic() {
        guard micWindow == nil, memeWindow == nil else { return }
        overlays.forEach { $0.window.orderOut(nil) }
        toolbar?.orderOut(nil)
        preview.window?.orderOut(nil)
        let w = MicWindow()
        w.onClose = { [weak self] in
            guard let self else { return }
            self.micWindow = nil
            self.preview.window?.orderFrontRegardless()
            self.overlays.forEach { $0.window.orderFrontRegardless() }
            self.toolbar?.orderFrontRegardless()
            self.overlays.first { $0.view.selection != nil }?.window.makeKey()
        }
        micWindow = w
        w.show()
    }
    @objc private func pickAudio(_ i: NSMenuItem) { Prefs.d.set(i.representedObject as? String ?? "master", forKey: "audio") }
    @objc private func pickQuality(_ i: NSMenuItem) {
        let parts = (i.representedObject as? String ?? "").split(separator: ":")
        guard parts.count == 2, let value = Int(parts[1]) else { return }
        Prefs.d.set(value, forKey: String(parts[0]))
        overlays.forEach { $0.view.needsDisplay = true }   // el tamaño bajo el recuadro
    }
    @objc private func toggleCountdown() { Prefs.d.set(!Prefs.countdown, forKey: "countdown") }
    @objc private func openPanel() { closeTool(); AppDelegate.shared?.showPanel(path: "clip") }
    @objc private func openSettings() { closeTool(); AppDelegate.shared?.showSettings() }
    @objc private func openGuide() { closeTool(); AppDelegate.shared?.showOnboarding() }
    @objc private func checkUpdates() {
        Task { await Updater.shared.check(silent: false); refreshOptionsTitle()
            if Updater.shared.available == nil { closeTool(); AppDelegate.shared?.showSettings() }
        }
    }
    @objc private func installUpdate() { closeTool(); AppDelegate.shared?.showSettings(); Task { await Updater.shared.install() } }
    @objc private func quit() { NSApp.terminate(nil) }

    func updatesChanged() { refreshOptionsTitle() }

    // MARK: grabar

    func record() {
        guard state == .choosing, memeWindow == nil, micWindow == nil else { return }
        guard let sel = overlays.first(where: { $0.view.selection != nil }), let s = sel.view.selection,
              let screen = sel.window.screen else { NSSound.beep(); return }
        let b = sel.view.bounds
        let crop = CGRect(x: s.minX / b.width, y: (b.height - s.maxY) / b.height, width: s.width / b.width, height: s.height / b.height)
        let id = sel.view.displayID
        Prefs.lastZone = (crop, id)
        let f = screen.frame
        let zone = NSRect(x: f.minX + s.minX, y: f.minY + s.minY, width: s.width, height: s.height)
        let scale = screen.backingScaleFactor
        let lay = layout
        closeTool()
        state = .finishing   // bloquea mientras arranca
        Task { await start(crop: crop, display: id, zone: zone, scale: scale, layout: lay) }
    }

    private func start(crop: CGRect, display: CGDirectDisplayID, zone: NSRect, scale: CGFloat, layout: String) async {
        guard await Server.base() != nil else {
            state = .idle
            alert("Abre Ableton", "Upload-it graba el sonido y monta los vídeos con el dispositivo que tienes en el Master. Abre tu proyecto en Ableton y vuelve a intentarlo.")
            return
        }
        focusAbleton()
        await frame.show(around: zone, countdown: Prefs.countdown ? 3 : 0)
        let overlayOn = layout != "pantalla" && Prefs.camOn
        memeUsed = overlayOn ? Prefs.meme : ""
        let camOn = overlayOn && memeUsed.isEmpty
        do {
            try await Server.post("api/clip/start", ["audio": Prefs.audio])
            try await recorder.start(displayID: display, crop: crop, scale: scale, camera: camOn, cameraID: Prefs.camID,
                                     fps: Prefs.fps, maxHeight: max(2400, Prefs.outSize.h))
            if Prefs.mic { try await recorder.startMic(id: Prefs.micID) }
        } catch {
            frame.hide()
            _ = await recorder.stop()
            _ = try? await Server.post("api/clip/cancel")
            state = .idle
            alert("No se pudo empezar a grabar", Recorder.explain(error))
            return
        }
        self.layout = layout
        startedAt = Date()
        state = .recording
        showPill(near: zone)
        if let s = recorder.cameraSession { bubble.show(session: s, zone: zone) }
        // «Parar» en el dispositivo de Ableton también termina la grabación.
        watch = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.state == .recording,
                      let st = try? await Server.state(), (st["stopRequested"] as? Bool) == true else { return }
                await self.finish()
            }
        }
    }

    private func showPill(near zone: NSRect) {
        let dot = NSView()
        dot.wantsLayer = true
        dot.layer?.backgroundColor = NSColor.systemRed.cgColor
        dot.layer?.cornerRadius = 5
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.widthAnchor.constraint(equalToConstant: 10).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 10).isActive = true
        let time = NSTextField(labelWithString: "0:00")
        time.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
        time.textColor = .white
        pillTime = time
        let stop = ToolButton(title: "Parar", target: self, action: #selector(stopPressed))
        stop.bezelStyle = .rounded
        stop.font = .systemFont(ofSize: 13, weight: .semibold)
        let stack = NSStackView(views: [dot, time, stop])
        stack.spacing = 10
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 7, left: 14, bottom: 7, right: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let bg = hudBackground(radius: 19)
        bg.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: bg.leadingAnchor), stack.trailingAnchor.constraint(equalTo: bg.trailingAnchor),
            stack.topAnchor.constraint(equalTo: bg.topAnchor), stack.bottomAnchor.constraint(equalTo: bg.bottomAnchor),
        ])
        let size = stack.fittingSize
        let p = FloatingPanel(size: size)
        p.level = .statusBar
        bg.frame = NSRect(origin: .zero, size: size)
        p.contentView = bg
        let screen = NSScreen.screens.first { $0.frame.intersects(zone) } ?? NSScreen.main
        if let f = screen?.visibleFrame { p.setFrameOrigin(NSPoint(x: f.midX - size.width / 2, y: f.minY + 24)) }
        p.orderFrontRegardless()
        pill = p
        pillTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let t = Int(Date().timeIntervalSince(self.startedAt))
                self.pillTime?.stringValue = "\(t / 60):" + String(format: "%02d", t % 60)
            }
        }
    }

    @objc private func stopPressed() { Task { await finish() } }

    func finish() async {
        guard state == .recording else { return }
        state = .finishing
        watch?.invalidate(); watch = nil
        pillTimer?.invalidate(); pillTimer = nil
        pill?.orderOut(nil); pill = nil
        bubble.hide()
        frame.hide()
        let duration = Date().timeIntervalSince(startedAt)
        // El panel sale ya, mientras se monta el vídeo.
        AppDelegate.shared?.showPanel(path: "clip")
        do {
            try await Server.post("api/clip/stop")
            let r = await recorder.stop()
            guard let screen = r["screen"] as? [String: Any] else {
                throw AppError("No se grabó la pantalla. Revisa el permiso de «Grabación de pantalla» de Upload-it.")
            }
            try await Server.post("api/clip/local", ["kind": "screen", "path": screen["path"] ?? "", "start": screen["start"] ?? 0])
            if let cam = r["cam"] as? [String: Any] {
                try await Server.post("api/clip/local", ["kind": "cam", "path": cam["path"] ?? "", "start": cam["start"] ?? 0])
            }
            if let mic = r["mic"] as? [String: Any] {
                try await Server.post("api/clip/local", ["kind": "mic", "path": mic["path"] ?? "", "start": mic["start"] ?? 0])
            }
            if !memeUsed.isEmpty {
                // Se pasa una copia temporal, como la pantalla y la cámara.
                let src = URL(fileURLWithPath: memeUsed)
                let copy = FileManager.default.temporaryDirectory
                    .appendingPathComponent("uploadit-meme-\(Int(Recorder.now())).\(src.pathExtension.lowercased())")
                try FileManager.default.copyItem(at: src, to: copy)
                try await Server.post("api/clip/local", ["kind": "meme", "path": copy.path, "start": 0])
            }
            let out = Prefs.outSize
            try await Server.post("api/clip/render", ["crop": ["x": 0, "y": 0, "w": 1, "h": 1], "layout": layout,
                                                      "size": ["w": out.w, "h": out.h], "fps": Prefs.fps, "mbps": Prefs.mbps,
                                                      "corner": Prefs.corner, "duration": duration])
            state = .idle
        } catch {
            state = .idle
            alert("No se pudo guardar el clip", Recorder.explain(error))
        }
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        activateApp()
        a.runModal()
    }
}
