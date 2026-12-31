// Upload-it — app nativa de macOS.
// La interfaz es el panel web que sirve el dispositivo de Ableton (localhost:7777);
// la app pone la ventana, el selector de zona y la grabación nativa de pantalla y cámara.

import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
