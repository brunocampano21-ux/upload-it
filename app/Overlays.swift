import AppKit

final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - Zona de grabación sobre la pantalla (oscurece todo menos el recuadro)

final class SelectionView: NSView {
    var displayID: CGDirectDisplayID = CGMainDisplayID()
    var aspect: CGFloat = 9.0 / 16.0
    var selection: NSRect? { didSet { needsDisplay = true } }
    var onBegin: (() -> Void)?
    var onChange: (() -> Void)?
    var onEnter: (() -> Void)?
    var onEscape: (() -> Void)?
    /// Mientras se arrastra (posición en pantalla) y al soltar: para esconder la mini barra si estorba.
    var onDrag: ((NSPoint) -> Void)?
    var onDragEnd: (() -> Void)?
    /// Zona de la mini barra en pantalla: encima de ella el cursor es la flecha normal.
    var toolbarFrame: (() -> NSRect?)?

    private enum Drag { case create(NSPoint), move(NSPoint), resize(anchor: NSPoint) }
    private var drag: Drag?

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // El cursor se pone a mano (sin «cursor rects», que en macOS 27 cerraban la app).
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }

    private func cursor(at p: NSPoint) -> NSCursor {
        if drag == nil, let f = toolbarFrame?(), f.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) { return .arrow }
        guard let s = selection, s.width > 24, s.height > 24 else { return .crosshair }
        if corners(of: s).contains(where: { abs($0.x - p.x) < 10 && abs($0.y - p.y) < 10 }) { return .crosshair }
        return s.insetBy(dx: 10, dy: 10).contains(p) ? .openHand : .crosshair
    }

    override func cursorUpdate(with event: NSEvent) { cursor(at: convert(event.locationInWindow, from: nil)).set() }
    override func mouseMoved(with event: NSEvent) { cursor(at: convert(event.locationInWindow, from: nil)).set() }

    private func corners(of s: NSRect) -> [NSPoint] {
        [NSPoint(x: s.minX, y: s.minY), NSPoint(x: s.maxX, y: s.minY), NSPoint(x: s.minX, y: s.maxY), NSPoint(x: s.maxX, y: s.maxY)]
    }

    /// Ajusta el recuadro a una proporción nueva manteniendo su centro y su altura.
    /// Al cambiar de modo de cámara: mismo ancho y mismo borde de abajo, solo cambia el alto.
    func refitKeepingWidth() {
        guard let s = selection else { return }
        var w = s.width, h = w / aspect
        if h > bounds.height { h = bounds.height; w = h * aspect }
        let x = min(max(0, s.midX - w / 2), bounds.width - w)
        let y = min(max(0, s.minY), bounds.height - h)
        selection = NSRect(x: x, y: y, width: w, height: h)
    }

    /// Hueco que ocupará la cámara encima de la zona (solo en «cámara arriba»).
    private func cameraSlot(of s: NSRect) -> NSRect? {
        let out = Prefs.outSize
        let extra = s.width * CGFloat(out.h) / CGFloat(out.w) - s.height
        return extra > 4 ? NSRect(x: s.minX, y: s.maxY, width: s.width, height: extra) : nil
    }

    private func drawCameraSlot(_ r: NSRect) {
        NSColor(calibratedWhite: 1, alpha: 0.10).setFill()
        r.fill(using: .sourceOver)
        let path = NSBezierPath(rect: r.insetBy(dx: 0.5, dy: 0.5))
        path.setLineDash([3, 5], count: 2, phase: 0)
        NSColor(white: 1, alpha: 0.55).setStroke()
        path.stroke()
        let text = "Aquí va la cámara" as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .medium),
                                                    .foregroundColor: NSColor(white: 1, alpha: 0.9)]
        let sz = text.size(withAttributes: attrs)
        let visible = r.intersection(bounds)
        text.draw(at: NSPoint(x: visible.midX - sz.width / 2, y: visible.midY - sz.height / 2), withAttributes: attrs)
    }

    func refit() {
        guard let s = selection else { return }
        var h = (s.width * s.height / aspect).squareRoot(), w = h * aspect
        if w > bounds.width { w = bounds.width; h = w / aspect }
        if h > bounds.height { h = bounds.height; w = h * aspect }
        var r = NSRect(x: s.midX - w / 2, y: s.midY - h / 2, width: w, height: h)
        r.origin.x = min(max(0, r.minX), bounds.width - w)
        r.origin.y = min(max(0, r.minY), bounds.height - h)
        selection = r
    }

    override func draw(_ dirtyRect: NSRect) {
        let dim = NSBezierPath(rect: bounds)
        if let s = selection { dim.appendRect(s); dim.windingRule = .evenOdd }
        NSColor(calibratedWhite: 0, alpha: 0.45).setFill()
        dim.fill()
        guard let s = selection else { return }
        // Casi invisible, pero no del todo: si un píxel es 100 % transparente, macOS manda el clic a la ventana de debajo.
        NSColor(calibratedWhite: 1, alpha: 0.004).setFill()
        s.fill()
        drawSize(of: s)
        if let slot = cameraSlot(of: s) { drawCameraSlot(slot) }
        let edge = NSBezierPath(rect: s.insetBy(dx: -0.5, dy: -0.5))
        edge.lineWidth = 1
        edge.setLineDash([5, 4], count: 2, phase: 0)
        NSColor.white.setStroke()
        edge.stroke()
        for c in corners(of: s) {
            let dot = NSBezierPath(ovalIn: NSRect(x: c.x - 5, y: c.y - 5, width: 10, height: 10))
            NSColor.white.setFill(); dot.fill()
            NSColor(calibratedWhite: 0, alpha: 0.3).setStroke(); dot.lineWidth = 1; dot.stroke()
        }
    }

    /// Tamaño del vídeo que saldrá, debajo del recuadro.
    private func drawSize(of s: NSRect) {
        let out = Prefs.outSize
        let text = (Prefs.format == "custom" ? "\(out.w) × \(out.h)" : "\(Prefs.formatLabel) · \(out.w) × \(out.h)") as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                                                    .foregroundColor: NSColor(white: 1, alpha: 0.9)]
        let sz = text.size(withAttributes: attrs)
        var box = NSRect(x: s.midX - sz.width / 2 - 7, y: s.minY - sz.height - 12, width: sz.width + 14, height: sz.height + 6)
        if box.minY < 4 { box.origin.y = s.minY + 8 }
        NSColor(calibratedWhite: 0, alpha: 0.55).setFill()
        NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
        text.draw(at: NSPoint(x: box.minX + 7, y: box.minY + 3), withAttributes: attrs)
    }

    private var previous: NSRect?
    private var creating = false

    /// Clic sobre la mini barra: se le pasa a ella y no cuenta como selección.
    var onToolbarClick: ((NSPoint) -> Bool)?

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let f = toolbarFrame?(), f.contains(NSEvent.mouseLocation) {
            drag = nil
            _ = onToolbarClick?(NSEvent.mouseLocation)
            return
        }
        // Doble clic dentro del recuadro: empezar a grabar.
        if event.clickCount == 2, let s = selection, s.contains(p) { onEnter?(); return }
        window?.makeKey()
        if let s = selection, let corner = corners(of: s).first(where: { hypot($0.x - p.x, $0.y - p.y) < 14 }) {
            drag = .resize(anchor: NSPoint(x: corner.x == s.minX ? s.maxX : s.minX, y: corner.y == s.minY ? s.maxY : s.minY))
        } else if let s = selection, s.contains(p) || (cameraSlot(of: s)?.contains(p) ?? false) {
            drag = .move(NSPoint(x: p.x - s.minX, y: p.y - s.minY))
            NSCursor.closedHand.set()
        } else {
            drag = .create(p)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard drag != nil else { return }
        let p = convert(event.locationInWindow, from: nil)
        if case .create(let start)? = drag {
            if !creating {
                guard hypot(p.x - start.x, p.y - start.y) > 8 else { return }
                creating = true
                previous = selection
                onBegin?()
            }
        }
        onDrag?(NSEvent.mouseLocation)
        let W = bounds.width, H = bounds.height
        switch drag {
        case .move(let o)?:
            guard var s = selection else { return }
            s.origin.x = min(max(0, p.x - o.x), W - s.width)
            s.origin.y = min(max(0, p.y - o.y), H - s.height)
            selection = s
        case .create(let a)?, .resize(let a)?:
            let sx: CGFloat = p.x < a.x ? -1 : 1, sy: CGFloat = p.y < a.y ? -1 : 1
            var w = abs(p.x - a.x), h = abs(p.y - a.y)
            h = max(h, w / aspect); w = h * aspect
            let maxW = sx > 0 ? W - a.x : a.x, maxH = sy > 0 ? H - a.y : a.y
            if w > maxW { w = maxW; h = w / aspect }
            if h > maxH { h = maxH; w = h * aspect }
            selection = NSRect(x: sx > 0 ? a.x : a.x - w, y: sy > 0 ? a.y : a.y - h, width: w, height: h)
        case nil: break
        }
        onChange?()
    }

    override func mouseUp(with event: NSEvent) {
        guard drag != nil else { return }
        drag = nil
        onDragEnd?()
        // Si la zona nueva es diminuta, se recupera la anterior en vez de desaparecer.
        if let s = selection, s.width < 40 || s.height < 40 { selection = previous }
        previous = nil
        creating = false
        onChange?()
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onEscape?()
        case 36, 76: onEnter?()
        case 123, 124, 125, 126:                       // flechas: mover el recuadro (con ⇧, de 10 en 10)
            guard var s = selection else { return }
            let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
            switch event.keyCode {
            case 123: s.origin.x -= step
            case 124: s.origin.x += step
            case 125: s.origin.y -= step
            default: s.origin.y += step
            }
            s.origin.x = min(max(0, s.minX), bounds.width - s.width)
            s.origin.y = min(max(0, s.minY), bounds.height - s.height)
            selection = s
            onChange?()
        default: super.keyDown(with: event)
        }
    }
}

// MARK: - Iconos de la mini barra (dibujados, estilo de los de macOS)

enum ToolIcons {
    static func layout(_ kind: String) -> NSImage {
        let img = NSImage(size: NSSize(width: 26, height: 22), flipped: false) { _ in
            let frame = NSRect(x: 7.5, y: 1.5, width: 11, height: 19)
            let outline = NSBezierPath(roundedRect: frame, xRadius: 2.2, yRadius: 2.2)
            outline.lineWidth = 1.6
            NSColor.black.set()
            switch kind {
            case "esquina":
                outline.stroke()
                NSBezierPath(roundedRect: NSRect(x: 12.3, y: 13.6, width: 4.4, height: 5.2), xRadius: 1.2, yRadius: 1.2).fill()
            case "arriba":
                outline.stroke()
                NSGraphicsContext.saveGraphicsState()
                outline.addClip()
                NSRect(x: frame.minX, y: 12, width: frame.width, height: 9).fill()
                NSGraphicsContext.restoreGraphicsState()
            default:
                outline.setLineDash([2.4, 1.8], count: 2, phase: 0)
                outline.stroke()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}

// MARK: - Borde rojo y cuenta atrás durante la grabación

@MainActor
final class FrameOverlay {
    private var window: NSWindow?

    private var cancelled = false
    func cancel() { cancelled = true }

    /// Devuelve falso si se canceló durante la cuenta atrás.
    func show(around zone: NSRect, countdown: Int) async -> Bool {
        hide()
        cancelled = false
        let pad: CGFloat = 6                                  // el borde queda fuera de la zona grabada
        let frame = zone.insetBy(dx: -pad, dy: -pad)
        let w = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.level = .statusBar
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        let v = FrameView(frame: NSRect(origin: .zero, size: frame.size))
        v.pad = pad
        w.contentView = v
        w.setFrame(frame, display: true)
        w.orderFrontRegardless()
        window = w
        var n = countdown
        while n > 0 && !cancelled {
            v.number = n
            v.needsDisplay = true
            for _ in 0..<10 where !cancelled { try? await Task.sleep(nanoseconds: 100_000_000) }
            n -= 1
        }
        if cancelled { hide(); return false }
        v.number = 0
        v.needsDisplay = true
        v.displayIfNeeded()
        return true
    }

    func hide() {
        window?.orderOut(nil)
        window = nil
    }
}

final class FrameView: NSView {
    var pad: CGFloat = 6
    var number = 0

    override func draw(_ dirtyRect: NSRect) {
        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1.5), xRadius: 8, yRadius: 8)
        border.lineWidth = 3
        NSColor.systemRed.setStroke()
        border.stroke()
        guard number > 0 else { return }
        let inner = bounds.insetBy(dx: pad, dy: pad)
        NSColor(calibratedWhite: 0, alpha: 0.45).setFill()
        inner.fill()
        let s = "\(number)" as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: min(180, inner.height * 0.4), weight: .bold),
                                                    .foregroundColor: NSColor.white]
        let sz = s.size(withAttributes: attrs)
        s.draw(at: NSPoint(x: inner.midX - sz.width / 2, y: inner.midY - sz.height / 2), withAttributes: attrs)
    }
}

// MARK: - Ventanas flotantes (mini barra y pastilla de grabación)

final class FloatingPanel: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isFloatingPanel = true
        // Va después de isFloatingPanel, que si no lo baja y la barra queda debajo de la capa de selección.
        level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 1)
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }
    override var canBecomeKey: Bool { true }
}

/// Botón que responde al primer clic aunque la app no esté al frente (si no, el clic se pierde en la mini barra).
final class ToolButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Fondo de la mini barra: también acepta el primer clic.
final class HUDView: NSVisualEffectView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var area: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let a = area { removeTrackingArea(a) }
        let a = NSTrackingArea(rect: .zero, options: [.cursorUpdate, .mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(a); area = a
    }
    override func cursorUpdate(with event: NSEvent) { NSCursor.arrow.set() }
    override func mouseEntered(with event: NSEvent) { NSCursor.arrow.set() }
    override func mouseMoved(with event: NSEvent) { NSCursor.arrow.set() }
}

func hudBackground(radius: CGFloat) -> NSVisualEffectView {
    let v = HUDView()
    v.material = .hudWindow
    v.blendingMode = .behindWindow
    v.state = .active
    v.appearance = NSAppearance(named: .darkAqua)
    v.wantsLayer = true
    v.layer?.cornerRadius = radius
    v.layer?.masksToBounds = true
    v.layer?.borderWidth = 0.5
    v.layer?.borderColor = NSColor(white: 1, alpha: 0.14).cgColor
    return v
}

func toolDivider() -> NSView {
    let v = NSBox()
    v.boxType = .separator
    v.translatesAutoresizingMaskIntoConstraints = false
    v.heightAnchor.constraint(equalToConstant: 26).isActive = true
    return v
}
