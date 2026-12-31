import AppKit

/// Busca versiones nuevas en GitHub y se instala sola (la app y el dispositivo de Ableton).
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()
    struct Update { let version: String; let build: Int; let url: URL }

    @Published var status = ""
    @Published var busy = false
    @Published var available: Update?
    var onChange: (() -> Void)?

    private let latest = URL(string: "https://api.github.com/repos/brunocampano21-ux/upload-it/releases/latest")!

    static var currentBuild: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0") ?? 0 }
    static var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }

    func check(silent: Bool) async {
        if !silent { status = "Buscando…" }
        do {
            var req = URLRequest(url: latest)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.timeoutInterval = 15
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else {
                throw AppError(code == 404 ? "No puedo ver las versiones: el repositorio de GitHub tiene que ser público." : "GitHub no responde ahora.")
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String,
                  let build = Int(tag.split(separator: ".").last ?? ""),
                  let assets = json["assets"] as? [[String: Any]],
                  let link = assets.first(where: { ($0["name"] as? String) == "Upload-it.zip" })?["browser_download_url"] as? String,
                  let url = URL(string: link) else { throw AppError("La versión publicada no tiene el archivo de la app.") }
            let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            if build > Self.currentBuild {
                available = Update(version: version, build: build, url: url)
                status = "Hay una versión nueva: \(version)."
            } else {
                available = nil
                status = "Tienes la última versión."
            }
        } catch {
            if !silent { status = (error as? AppError)?.message ?? "No se pudo comprobar: \(error.localizedDescription)" }
        }
        onChange?()
    }

    func install() async {
        guard let u = available, !busy else { return }
        busy = true
        status = "Descargando la versión \(u.version)…"
        do {
            let (zip, _) = try await URLSession.shared.download(from: u.url)
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("uploadit-update-\(u.build)")
            try? FileManager.default.removeItem(at: dir)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, dir.path])
            let newApp = dir.appendingPathComponent("Upload-it.app")
            let newDevice = dir.appendingPathComponent("BeatUploader")
            guard FileManager.default.fileExists(atPath: newApp.appendingPathComponent("Contents/MacOS/Upload-it").path),
                  FileManager.default.fileExists(atPath: newDevice.appendingPathComponent("server.js").path) else {
                throw AppError("La descarga no es válida.")
            }
            status = "Instalando…"
            let app = Bundle.main.bundlePath
            let q = { (s: String) in "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
            let script = """
            #!/bin/bash
            # Espera a que se cierre Upload-it, cambia la app y el dispositivo de Ableton, y la vuelve a abrir.
            while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.3; done
            APP=\(q(app)); NEW=\(q(newApp.path)); DEV=\(q(newDevice.path))
            rm -rf "$APP.old"
            if mv "$APP" "$APP.old" && ditto "$NEW" "$APP"; then rm -rf "$APP.old"; else rm -rf "$APP"; mv "$APP.old" "$APP"; fi
            xattr -cr "$APP" 2>/dev/null
            /bin/bash "$APP/Contents/Resources/firmar.sh" "$APP"
            D="$HOME/Music/Ableton/User Library/Presets/Audio Effects/Max Audio Effect"
            if [ -d "$D/BeatUploader" ] && [ -f "$DEV/server.js" ]; then
              mv "$D/BeatUploader" "$HOME/.Trash/BeatUploader anterior $(date +%Y%m%d-%H%M%S)" && cp -R "$DEV" "$D/BeatUploader"
            fi
            open "$APP"
            """
            let sh = dir.appendingPathComponent("instalar.sh")
            try script.write(to: sh, atomically: true, encoding: .utf8)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/bash")
            p.arguments = [sh.path]
            try p.run()
            NSApp.terminate(nil)
        } catch {
            status = (error as? AppError)?.message ?? "No se pudo actualizar: \(error.localizedDescription)"
            busy = false
        }
    }

    private func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw AppError("No se pudo descomprimir la actualización.") }
    }
}
