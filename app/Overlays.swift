import AppKit

// MARK: - Selector de zona (como Mayús+Cmd+5)

final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class ZonePicker {
    private var windows: [NSWindow] = []
    private var continuation: CheckedContinuation<[String: Any], Never>?

    func pick(aspect: Double) async -> [String: Any] {
        focusAbleton()
        try? await Task.sleep(nanoseconds: 350_000_000)
        return await withCheckedContinuation { (c: CheckedContinuation<[String: Any], Never>) in
            continuation = c
            for screen in NSScreen.screens {
                let w = KeyableWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                w.level = .screenSaver
                w.isOpaque = false
                w.backgroundColor = .clear
                w.hasShadow = false
                w.isReleasedWhenClosed = false
                w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
                let v = PickView(frame: NSRect(origin: .zero, size: screen.frame.size))
                v.aspect = aspect
                v.displayID = screen.displayID
                v.onDone = { [weak self] result in self?.finish(result) }
                w.contentView = v
                w.setFrame(screen.frame, display: true)
                w.orderFrontRegardless()
                windows.append(w)
            }
            NSApp.activate(ignoringOtherApps: true)
            // La pantalla donde está el ratón recibe el teclado (Esc).
            let mouse = NSEvent.mouseLocation
            let target = windows.first { $0.frame.contains(mouse) } ?? windows.first
            target?.makeKey()
            target?.makeFirstResponder(target?.contentView)
            NSCursor.crosshair.push()
        }
    }

    private func finish(_ result: [String: Any]?) {
        NSCursor.pop()
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
        continuation?.resume(returning: result ?? ["cancel": true])
        continuation = nil
    }
}

final class PickView: NSView {
    var aspect: Double = 0
    var displayID: CGDirectDisplayID = CGMainDisplayID()
    var onDone: (([String: Any]?) -> Void)?
    private var start: NSPoint?
    private var selection: NSRect?

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func draw(_ dirtyRect: NSRect) {
        let dim = NSBezierPath(rect: bounds)
        if let s = selection {
            dim.appendRect(s)
            dim.windingRule = .evenOdd
        }
        NSColor(calibratedWhite: 0, alpha: 0.5).setFill()
        dim.fill()

        if let s = selection {
            let edge = NSBezierPath(rect: s.insetBy(dx: -1, dy: -1))
            edge.lineWidth = 2
            NSColor.white.setStroke()
            edge.stroke()
            let size = "\(Int(s.width)) × \(Int(s.height))" as NSString
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                                                        .foregroundColor: NSColor.white]
            let sz = size.size(withAttributes: attrs)
            let tag = NSRect(x: s.minX, y: max(4, s.minY - sz.height - 12), width: sz.width + 14, height: sz.height + 6)
            NSColor(calibratedWhite: 0.08, alpha: 0.9).setFill()
            NSBezierPath(roundedRect: tag, xRadius: 5, yRadius: 5).fill()
            size.draw(at: NSPoint(x: tag.minX + 7, y: tag.minY + 3), withAttributes: attrs)
        }

        let text = "Arrastra sobre la parte de Ableton que quieres en el vídeo  ·  Esc para cancelar" as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14, weight: .medium),
                                                    .foregroundColor: NSColor.white]
        let sz = text.size(withAttributes: attrs)
        let pill = NSRect(x: (bounds.width - sz.width) / 2 - 18, y: bounds.height - 100, width: sz.width + 36, height: 40)
        NSColor(calibratedWhite: 0.08, alpha: 0.92).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 10, yRadius: 10).fill()
        text.draw(at: NSPoint(x: pill.minX + 18, y: pill.minY + (40 - sz.height) / 2), withAttributes: attrs)
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        selection = nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let s = start else { return }
        let p = convert(event.locationInWindow, from: nil)
        let W = bounds.width, H = bounds.height
        let sx: CGFloat = p.x < s.x ? -1 : 1, sy: CGFloat = p.y < s.y ? -1 : 1
        var w = abs(p.x - s.x), h = abs(p.y - s.y)
        if aspect > 0 { h = max(h, w / aspect); w = h * aspect }
        let maxW = sx > 0 ? W - s.x : s.x, maxH = sy > 0 ? H - s.y : s.y
        if w > maxW { w = maxW; if aspect > 0 { h = w / aspect } }
        if h > maxH { h = maxH; if aspect > 0 { w = h * aspect } }
        selection = NSRect(x: sx > 0 ? s.x : s.x - w, y: sy > 0 ? s.y : s.y - h, width: w, height: h)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let s = selection, s.width >= 40, s.height >= 40 else {
            start = nil; selection = nil; needsDisplay = true
            return
        }
        let W = bounds.width, H = bounds.height
        onDone?(["x": s.minX / W, "y": (H - s.maxY) / H, "w": s.width / W, "h": s.height / H,
                 "screen": Int(displayID), "sw": W, "sh": H])
    }

    override func rightMouseDown(with event: NSEvent) { onDone?(nil) }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: onDone?(nil)                         // Esc
        case 36, 76: mouseUp(with: event)             // Enter
        default: super.keyDown(with: event)
        }
    }
}

// MARK: - Borde rojo y cuenta atrás durante la grabación

@MainActor
final class FrameOverlay {
    private var window: NSWindow?
    private var view: FrameView?

    func show(around zone: NSRect, countdown: Int) async {
        hide()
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
        view = v
        var n = countdown
        while n > 0 {
            v.number = n
            v.needsDisplay = true
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            n -= 1
        }
        v.number = 0
        v.needsDisplay = true
        v.displayIfNeeded()
    }

    func hide() {
        window?.orderOut(nil)
        window = nil
        view = nil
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
