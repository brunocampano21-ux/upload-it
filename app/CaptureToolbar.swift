import AppKit

/// La mini barra y la zona sobre la pantalla.
extension CaptureController {
    // MARK: construir la herramienta

    func buildTool() {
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

    func buildToolbar() {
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
    func placeToolbar() {
        guard let panel = toolbar else { return }
        let active = overlays.first { $0.view.selection != nil }?.window.screen ?? NSScreen.main
        guard let f = active?.visibleFrame else { return }
        let s = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: f.midX - s.width / 2, y: f.minY + 46))
    }

    /// Pulsa el botón de la mini barra que hay en ese punto de la pantalla.
    func clickToolbar(at screenPoint: NSPoint) -> Bool {
        guard let t = toolbar, let content = t.contentView else { return false }
        let inWindow = t.convertPoint(fromScreen: screenPoint)
        var v = content.hitTest(content.superview?.convert(inWindow, from: nil) ?? inWindow)
        while let view = v, !(view is NSButton) { v = view.superview }
        guard let button = v as? NSButton else { return false }
        button.performClick(nil)
        return true
    }

    /// Si al arrastrar la zona el cursor pasa por la mini barra, la barra se desvanece; vuelve al alejarse o al soltar.
    func dodgeToolbar(cursor p: NSPoint) {
        guard let f = toolbar?.frame else { return }
        setToolbarHidden(f.insetBy(dx: -30, dy: -30).contains(p))
    }

    func setToolbarHidden(_ hide: Bool) {
        guard let t = toolbar, hide != toolbarHidden else { return }
        toolbarHidden = hide
        t.ignoresMouseEvents = hide
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = hide ? 0.18 : 0.25
            t.animator().alphaValue = hide ? 0 : 1
        }
    }

    func refreshLayoutButtons() {
        for b in layoutButtons {
            let on = b.identifier?.rawValue == layout
            b.layer?.backgroundColor = on ? NSColor(white: 1, alpha: 0.16).cgColor : NSColor.clear.cgColor
            b.contentTintColor = on ? .white : NSColor(white: 1, alpha: 0.7)
        }
    }

    // MARK: vista previa

    @objc func togglePreview() {
        Prefs.preview = !Prefs.preview
        refreshPreviewButton()
        if Prefs.preview { showPreview() } else { preview.hide() }
    }

    func refreshPreviewButton() {
        let on = Prefs.preview
        previewButton?.image = NSImage(systemSymbolName: on ? "eye" : "eye.slash", accessibilityDescription: "Vista previa")
        previewButton?.contentTintColor = on ? .white : NSColor(white: 1, alpha: 0.6)
        previewButton?.layer?.backgroundColor = on ? NSColor(white: 1, alpha: 0.16).cgColor : NSColor.clear.cgColor
        previewButton?.toolTip = on ? "Quitar la vista previa" : "Ver cómo quedará"
    }

    func showPreview() {
        preview.show { [weak self] in
            guard let self, let sel = self.overlays.first(where: { $0.view.selection != nil }), let s = sel.view.selection,
                  let screen = sel.window.screen, s.width > 1, s.height > 1 else { return nil }
            let b = sel.view.bounds
            let crop = CGRect(x: s.minX / b.width, y: (b.height - s.maxY) / b.height, width: s.width / b.width, height: s.height / b.height)
            let frame = NSRect(x: screen.frame.minX + s.minX, y: screen.frame.minY + s.minY, width: s.width, height: s.height)
            return .init(display: sel.view.displayID, crop: crop, screen: screen, frame: frame)
        }
    }

    func refreshOptionsTitle() {
        optionsButton?.title = Updater.shared.available != nil ? "Opciones  •  ⌄" : "Opciones  ⌄"
    }

    // MARK: acciones de la barra

    @objc func closePressed() { closeTool() }
    @objc func recordPressed() { record() }

    @objc func layoutPressed(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        layout = id
        Prefs.layout = id
        refreshLayoutButtons()
        for o in overlays { o.view.aspect = CGFloat(Prefs.aspect(for: id)); o.view.refitKeepingWidth() }
    }
}
