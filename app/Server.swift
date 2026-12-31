import Foundation

/// Conexión con el servidor del dispositivo de Ableton (normalmente http://localhost:7777).
enum Server {
    private static var cached: URL?

    static func base() async -> URL? {
        if let c = cached, (try? await state(at: c)) != nil { return c }
        for port in 7777...7786 {
            guard let u = URL(string: "http://localhost:\(port)/") else { continue }
            if (try? await state(at: u)) != nil { cached = u; return u }
        }
        cached = nil
        return nil
    }

    static func state(at base: URL? = nil) async throws -> [String: Any] {
        guard let b = base ?? cached else { throw AppError("Sin conexión con Ableton.") }
        var req = URLRequest(url: b.appendingPathComponent("api/clip/state"))
        req.timeoutInterval = 0.8
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["inAbleton"] != nil else { throw AppError("Respuesta no válida") }
        return json
    }

    @discardableResult
    static func post(_ path: String, _ body: [String: Any] = [:]) async throws -> [String: Any] {
        guard let b = await base() else { throw AppError("Abre Ableton con el dispositivo Upload-it en el Master.") }
        var req = URLRequest(url: b.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard let h = resp as? HTTPURLResponse, h.statusCode < 300 else {
            throw AppError(json["error"] as? String ?? "El dispositivo de Ableton no respondió.")
        }
        return json
    }
}
