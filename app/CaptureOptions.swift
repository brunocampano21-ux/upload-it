import AppKit

/// Los menús de la mini barra: tamaño del vídeo y opciones.
extension CaptureController {
    // MARK: tamaño del vídeo

    @objc func formatPressed(_ sender: NSButton) {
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

    func twoLines(_ title: String, _ info: String) -> NSAttributedString {
        let s = NSMutableAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)])
        let p = NSMutableParagraphStyle()
        p.lineBreakMode = .byWordWrapping
        s.append(NSAttributedString(string: "\n" + wrap(info, 46), attributes: [.font: NSFont.systemFont(ofSize: 11.5),
                                                                              .foregroundColor: NSColor.secondaryLabelColor,
                                                                              .paragraphStyle: p]))
        return s
    }

    /// Corta el texto en líneas para que el menú no se haga larguísimo.
    func wrap(_ text: String, _ width: Int) -> String {
        var lines: [String] = [], line = ""
        for word in text.split(separator: " ") {
            if line.count + word.count + 1 > width, !line.isEmpty { lines.append(line); line = "" }
            line += (line.isEmpty ? "" : " ") + word
        }
        if !line.isEmpty { lines.append(line) }
        return lines.joined(separator: "\n")
    }

    @objc func pickFormat(_ i: NSMenuItem) {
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

    @objc func customFormat() {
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
    func fill(_ view: SelectionView) {
        let b = view.bounds
        var w = b.width, h = w / view.aspect
        if h > b.height { h = b.height; w = h * view.aspect }
        view.selection = NSRect(x: (b.width - w) / 2, y: (b.height - h) / 2, width: w, height: h)
        placeToolbar()
    }

    func formatChanged() {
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

    @objc func optionsPressed(_ sender: NSButton) {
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

    @objc func pickCamera(_ i: NSMenuItem) {
        let id = i.representedObject as? String ?? ""
        Prefs.camOn = !id.isEmpty
        Prefs.meme = ""
        if !id.isEmpty { Prefs.camID = id }
        for o in overlays { o.view.aspect = CGFloat(Prefs.aspect(for: layout)); o.view.refitKeepingWidth() }
    }
    @objc func chooseMeme() {
        guard memeWindow == nil else { return }
        overlays.forEach { $0.window.orderOut(nil) }
        toolbar?.orderOut(nil)
        preview.window?.orderOut(nil)
        let w = MemeWindow()
        w.onClose = { [weak self] picked in self?.memeClosed(picked: picked) }
        memeWindow = w
        w.show()
    }

    func memeClosed(picked: Bool) {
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

    @objc func pickCorner(_ i: NSMenuItem) { Prefs.d.set(i.representedObject as? String ?? "ad", forKey: "corner") }
    @objc func chooseMic() {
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
    @objc func pickAudio(_ i: NSMenuItem) { Prefs.d.set(i.representedObject as? String ?? "master", forKey: "audio") }
    @objc func pickQuality(_ i: NSMenuItem) {
        let parts = (i.representedObject as? String ?? "").split(separator: ":")
        guard parts.count == 2, let value = Int(parts[1]) else { return }
        Prefs.d.set(value, forKey: String(parts[0]))
        overlays.forEach { $0.view.needsDisplay = true }   // el tamaño bajo el recuadro
    }
    @objc func toggleCountdown() { Prefs.d.set(!Prefs.countdown, forKey: "countdown") }
    @objc func openPanel() { closeTool(); AppDelegate.shared?.showPanel(path: "clip") }
    @objc func openSettings() { closeTool(); AppDelegate.shared?.showSettings() }
    @objc func openGuide() { closeTool(); AppDelegate.shared?.showOnboarding() }
    @objc func checkUpdates() {
        Task { await Updater.shared.check(silent: false); refreshOptionsTitle()
            if Updater.shared.available == nil { closeTool(); AppDelegate.shared?.showSettings() }
        }
    }
    @objc func installUpdate() { closeTool(); AppDelegate.shared?.showSettings(); Task { await Updater.shared.install() } }
    @objc func quit() { NSApp.terminate(nil) }

    func updatesChanged() { refreshOptionsTitle() }
}
