import AppKit
import WebKit

@MainActor
final class MainWindowController: NSWindowController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, NSDraggingSource {
    private var web: WKWebView!
    private var bridge: Bridge!
    private var base: URL?
    private var retry: Timer?
    private var lastDownload: URL?
    private var pending = ""
    private var lastDrag: NSEvent?

    init() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 760),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        w.title = "Upload-it"
        w.titlebarAppearsTransparent = true
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = NSColor(calibratedWhite: 0.06, alpha: 1)
        w.minSize = NSSize(width: 800, height: 640)
        w.center()
        w.setFrameAutosaveName("UploadItCompacta")
        w.collectionBehavior = [.moveToActiveSpace]
        super.init(window: w)

        let config = WKWebViewConfiguration()
        let ucc = WKUserContentController()
        bridge = Bridge()
        ucc.addScriptMessageHandler(bridge, contentWorld: .page, name: "uploadit")
        config.userContentController = ucc
        config.preferences.setValue(true, forKey: "developerExtrasEnabled")
        config.mediaTypesRequiringUserActionForPlayback = []

        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.underPageBackgroundColor = NSColor(calibratedWhite: 0.06, alpha: 1)
        w.contentView = web
        // Para arrastrar una toma fuera hace falta el último movimiento del ratón con el botón pulsado.
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDragged) { [weak self] e in
            if e.window === self?.window { self?.lastDrag = e }
            return e
        }
    }

    // MARK: arrastrar una toma al Finder, a AirDrop o a un chat

    func dragTake(path: String, n: Int) {
        let src = URL(fileURLWithPath: path)
        guard src.lastPathComponent.range(of: #"^toma-\d+\.mp4$"#, options: .regularExpression) != nil,
              FileManager.default.fileExists(atPath: src.path),
              NSEvent.pressedMouseButtons & 1 == 1, let e = lastDrag, let web else { return }
        // Se arrastra una copia con un nombre que se entienda.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Upload-it", isDirectory: true)
        let copy = dir.appendingPathComponent("Toma \(n).mp4")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: copy)
            try FileManager.default.copyItem(at: src, to: copy)
        } catch { return }
        let item = NSDraggingItem(pasteboardWriter: copy as NSURL)
        let p = web.convert(e.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: p.x - 32, y: p.y - 32, width: 64, height: 64),
                              contents: NSWorkspace.shared.icon(forFile: copy.path))
        web.beginDraggingSession(with: [item], event: e, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }

    required init?(coder: NSCoder) { fatalError("no se usa") }

    private var smallFrame: NSRect?

    /// Vista previa ampliada: la ventana ocupa la pantalla y luego vuelve a su sitio.
    func zoom(_ on: Bool) {
        guard let w = window else { return }
        if on, smallFrame == nil, let screen = w.screen ?? NSScreen.main {
            smallFrame = w.frame
            w.setFrame(screen.visibleFrame, display: true, animate: true)
        } else if !on, let f = smallFrame {
            smallFrame = nil
            w.setFrame(f, display: true, animate: true)
        }
    }

    func reload() { if base == nil { connect() } else { web.reload() } }

    var isOpen: Bool { window.map { $0.isVisible || $0.isMiniaturized } ?? false }

    /// Vuelve a ponerlo delante tal como estaba, sin cambiar de página.
    func bringBack() {
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(web)       // que el teclado funcione sin tener que hacer clic antes
        activateApp()
    }

    /// Muestra el panel en una página: "" (vídeo largo) o "clip".
    func show(path: String) {
        pending = path
        comeToFront()
        if let b = base {
            let target = b.appendingPathComponent(path)
            if web.url?.path != target.path { web.load(URLRequest(url: target)) }
        } else {
            connect()
        }
    }

    /// macOS no deja que una app se ponga delante sola (se quedaría detrás de Ableton):
    /// se ordena la ventana por encima y se pide al sistema que active Upload-it.
    private func comeToFront() {
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
        window?.makeFirstResponder(web)
        activateApp()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            guard !NSApp.isActive else { return }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config)
        }
    }

    // MARK: conexión con el dispositivo de Ableton

    private func connect() {
        retry?.invalidate()
        Task { @MainActor in
            if let url = await Server.base() {
                self.base = url
                self.web.load(URLRequest(url: url.appendingPathComponent(self.pending)))
            } else {
                self.base = nil
                self.web.loadHTMLString(Self.waitingPage, baseURL: nil)
                self.retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
                    Task { @MainActor in self?.connect() }
                }
            }
        }
    }

    static let waitingPage = """
    <!doctype html><html lang="es"><meta charset="utf-8"><style>
    html,body{margin:0;height:100%;background:#0f0f0f;color:#f1f1f1;font:15px -apple-system,system-ui,sans-serif}
    body{display:grid;place-items:center;text-align:center}
    .c{max-width:440px;padding:24px} h1{font-size:24px;margin:0 0 10px}
    p{color:#aaa;line-height:1.5;margin:0} .d{width:8px;height:8px;border-radius:50%;background:#3ea6ff;margin:22px auto 0;animation:p 1.2s infinite}
    @keyframes p{50%{opacity:.25}}
    </style><div class="c"><h1>Abre Ableton</h1>
    <p>Upload-it se conecta con el dispositivo que tienes en el Master. Abre tu proyecto en Ableton y esta ventana se pondrá en marcha sola.</p>
    <div class="d"></div></div></html>
    """

    // MARK: navegación

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.allow); return }
        if action.shouldPerformDownload { decisionHandler(.download); return }
        let local = url.host == "localhost" || url.host == "127.0.0.1"
        if ["about", "data", "blob"].contains(url.scheme ?? "") { decisionHandler(.allow); return }
        // Google no deja iniciar sesión dentro de apps: la conexión con YouTube se hace en el navegador.
        if local && url.path == "/auth" {
            decisionHandler(.cancel)
            // Si Ableton ya no está, se enseña «Abre Ableton» en vez de una página de error en el navegador.
            Task { @MainActor in
                if await Server.base() != nil {
                    var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
                    parts?.queryItems = [URLQueryItem(name: "from", value: "app")]
                    NSWorkspace.shared.open(parts?.url ?? url)
                }
                else { self.base = nil; self.pending = ""; self.connect() }
            }
            return
        }
        if local { decisionHandler(.allow); return }
        NSWorkspace.shared.open(url)
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
        if let r = response.response as? HTTPURLResponse,
           let cd = r.value(forHTTPHeaderField: "Content-Disposition"), cd.contains("attachment") {
            decisionHandler(.download)
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        base = nil
        connect()
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    // MARK: descargas («Descargar MP4»)

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping @MainActor (URL?) -> Void) {
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let name = suggestedFilename as NSString
        var url = dir.appendingPathComponent(suggestedFilename)
        var i = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(name.deletingPathExtension) \(i).\(name.pathExtension)")
            i += 1
        }
        lastDownload = url
        completionHandler(url)
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let u = lastDownload { NSWorkspace.shared.activateFileViewerSelecting([u]) }
    }

    // MARK: diálogos, archivos, enlaces nuevos y permisos

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = action.request.url { NSWorkspace.shared.open(u) }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
        let a = NSAlert()
        a.messageText = message
        a.runModal()
        completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
        let a = NSAlert()
        a.messageText = message
        a.addButton(withTitle: "Aceptar")
        a.addButton(withTitle: "Cancelar")
        completionHandler(a.runModal() == .alertFirstButtonReturn)
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor ([URL]?) -> Void) {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = parameters.allowsMultipleSelection
        p.canChooseDirectories = false
        p.begin { r in completionHandler(r == .OK ? p.urls : nil) }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(.grant)
    }
}
