import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// Tus memes: las fotos, GIF y vídeos que añades, copiados en la carpeta de la app.
@MainActor
final class MemeLibrary: ObservableObject {
    static let types: [UTType] = [.png, .jpeg, .gif, .mpeg4Movie, .quickTimeMovie]
    static let extensions = ["png", "jpg", "jpeg", "gif", "mp4", "mov", "m4v"]
    static let videos = ["mp4", "mov", "m4v"]

    @Published var items: [URL] = []
    @Published var selected = Prefs.camOn ? Prefs.meme : ""
    @Published var note = ""
    private var thumbs: [URL: NSImage] = [:]

    private let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Upload-it/Memes", isDirectory: true)

    init() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        reload()
        // El meme elegido antes de existir este panel también entra en la colección.
        let old = Prefs.meme
        if !old.isEmpty, !items.contains(where: { $0.path == old }), let copy = copyIn(URL(fileURLWithPath: old)) {
            Prefs.meme = copy.path
            if !selected.isEmpty { selected = copy.path }
            reload()
        }
    }

    func reload() {
        let all = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.addedToDirectoryDateKey])) ?? []
        let date = { (u: URL) in (try? u.resourceValues(forKeys: [.addedToDirectoryDateKey]))?.addedToDirectoryDate ?? .distantPast }
        items = all.filter { Self.extensions.contains($0.pathExtension.lowercased()) }.sorted { date($0) > date($1) }
    }

    private func copyIn(_ source: URL) -> URL? {
        guard Self.extensions.contains(source.pathExtension.lowercased()) else { return nil }
        let name = source.deletingPathExtension().lastPathComponent
        var target = folder.appendingPathComponent(source.lastPathComponent)
        var n = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("\(name) \(n).\(source.pathExtension)")
            n += 1
        }
        return (try? FileManager.default.copyItem(at: source, to: target)) == nil ? nil : target
    }

    func add(_ urls: [URL]) {
        let added = urls.compactMap { copyIn($0) }
        note = added.count == urls.count ? "" : "Solo valen fotos PNG o JPG, GIF y vídeos MP4 o MOV."
        reload()
    }

    /// Quita la copia de la colección (va a la Papelera); tu archivo original no se toca.
    func remove(_ url: URL) {
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        if selected == url.path { selected = "" }
        if Prefs.meme == url.path { Prefs.meme = "" }
        reload()
    }

    func thumb(_ url: URL) -> NSImage? {
        if let t = thumbs[url] { return t }
        var image: NSImage?
        if Self.videos.contains(url.pathExtension.lowercased()) {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            g.appliesPreferredTrackTransform = true
            g.maximumSize = CGSize(width: 320, height: 320)
            if let cg = try? g.copyCGImage(at: .zero, actualTime: nil) { image = NSImage(cgImage: cg, size: .zero) }
        } else {
            image = NSImage(contentsOf: url)
        }
        thumbs[url] = image
        return image
    }
}

private let accent = Color(red: 0.243, green: 0.651, blue: 1)

private struct MemeTile: View {
    @ObservedObject var library: MemeLibrary
    let url: URL
    let pick: () -> Void
    @State private var over = false

    var body: some View {
        let on = library.selected == url.path
        let kind = url.pathExtension.lowercased()
        ZStack {
            Color.white.opacity(0.06)
            if let image = library.thumb(url) {
                Image(nsImage: image).resizable().scaledToFill().frame(width: 128, height: 160).clipped()
            }
        }
        .frame(width: 128, height: 160)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? accent : Color.white.opacity(over ? 0.35 : 0.1), lineWidth: on ? 3 : 1))
        .overlay(alignment: .bottomLeading) {
            if kind == "gif" || MemeLibrary.videos.contains(kind) {
                Text(kind == "gif" ? "GIF" : "VÍDEO").font(.system(size: 10, weight: .bold))
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 5)).padding(8)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture(perform: pick)
        .overlay(alignment: .topTrailing) {
            if over {
                Button("Quitar") { library.remove(url) }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color.black.opacity(0.75), in: Capsule()).padding(7)
            }
        }
        .onHover { over = $0 }
        .help(url.lastPathComponent)
    }
}

private struct MemeView: View {
    @ObservedObject var library: MemeLibrary
    let add: () -> Void
    let use: (String) -> Void
    let camera: () -> Void
    let done: () -> Void
    @State private var dropping = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Memes").font(.system(size: 22, weight: .bold))
                Text("Salen en el hueco de la cámara. Añade los tuyos o arrástralos aquí.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 128, maximum: 128), spacing: 12)], alignment: .leading, spacing: 12) {
                    Button(action: add) {
                        VStack(spacing: 8) {
                            Image(systemName: "plus").font(.system(size: 26, weight: .light))
                            Text("Añadir").font(.system(size: 12, weight: .semibold))
                        }
                        .frame(width: 128, height: 160)
                        .contentShape(Rectangle())
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
                    }
                    .buttonStyle(.plain)
                    ForEach(library.items, id: \.self) { url in
                        MemeTile(library: library, url: url) { use(url.path) }
                    }
                }
                .padding(2)
            }
            if !library.note.isEmpty { Text(library.note).font(.system(size: 12)).foregroundStyle(.orange) }
            HStack {
                Button("Usar la cámara", action: camera)
                Spacer()
                Button("Cerrar", action: done).keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 588, height: 480)
        .background(Color(white: 0.09))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(dropping ? accent : .clear, lineWidth: 2))
        .onDrop(of: [UTType.fileURL], isTargeted: $dropping) { providers in
            for p in providers {
                _ = p.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in library.add([url]) }
                }
            }
            return true
        }
    }
}

/// La ventana del panel de memes.
@MainActor
final class MemeWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let library = MemeLibrary()
    /// Se llama al cerrar; «true» si se ha elegido un meme.
    var onClose: ((Bool) -> Void)?
    private var picked = false

    func show() {
        let view = MemeView(library: library,
                            add: { [weak self] in self?.add() },
                            use: { [weak self] path in
                                Prefs.meme = path
                                Prefs.camOn = true
                                self?.picked = true
                                self?.close()
                            },
                            camera: { [weak self] in
                                Prefs.meme = ""
                                Prefs.camOn = true
                                self?.close()
                            },
                            done: { [weak self] in self?.close() })
        let w = NSWindow(contentViewController: NSHostingController(rootView: view))
        w.styleMask = [.titled, .closable]
        w.title = "Memes"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.appearance = NSAppearance(named: .darkAqua)
        w.backgroundColor = NSColor(calibratedWhite: 0.09, alpha: 1)
        w.level = .floating
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.center()
        window = w
        activateApp()
        w.makeKeyAndOrderFront(nil)
    }

    private func add() {
        guard let window else { return }
        let p = NSOpenPanel()
        p.allowedContentTypes = MemeLibrary.types
        p.allowsMultipleSelection = true
        p.prompt = "Añadir"
        p.beginSheetModal(for: window) { [weak self] r in
            if r == .OK { self?.library.add(p.urls) }
        }
    }

    func close() { window?.close() }

    func windowWillClose(_ notification: Notification) {
        window = nil
        onClose?(picked)
    }
}
