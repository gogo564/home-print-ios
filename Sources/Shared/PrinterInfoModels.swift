import Foundation

struct PrinterInfo: Decodable {
    let name: String?
    let uri: String?
    let state: String?
    let stateMessage: String?
    let queuedJobs: Int?
    let stateReasons: [String]?
}

struct AdminSettings: Codable {
    var retentionDays: Int
}

struct AdminUser: Decodable, Identifiable {
    let id: Int
    let username: String
    let role: String
    let isProtected: Bool?

    enum CodingKeys: String, CodingKey {
        case id, username, role
        case isProtected = "protected"
    }
}

struct VersionInfo: Decodable {
    let version: String
}

extension APIClient {

    static func printerInfo(_ cfg: ServerConfig, uri: String) async throws -> PrinterInfo {
        guard let base = url(cfg, "/api/printer-info") else { throw APIError.badURL }
        var comp = URLComponents(url: base, resolvingAgainstBaseURL: false)
        comp?.queryItems = [URLQueryItem(name: "uri", value: uri)]
        guard let u = comp?.url else { throw APIError.badURL }
        var req = URLRequest(url: u)
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        if (resp as? HTTPURLResponse)?.statusCode == 401 {
            try await login(cfg)
            return try await printerInfo(cfg, uri: uri)
        }
        guard let info = try? JSONDecoder().decode(PrinterInfo.self, from: data) else {
            throw APIError.decode
        }
        return info
    }

    static func version(_ cfg: ServerConfig) async throws -> String {
        guard let u = url(cfg, "/api/version") else { throw APIError.badURL }
        var req = URLRequest(url: u)
        req.timeoutInterval = 20
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let v = try? JSONDecoder().decode(VersionInfo.self, from: data) else {
            throw APIError.decode
        }
        return v.version
    }

    static func adminSettings(_ cfg: ServerConfig) async throws -> AdminSettings {
        guard let u = url(cfg, "/api/admin/settings") else { throw APIError.badURL }
        var req = URLRequest(url: u)
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        if (resp as? HTTPURLResponse)?.statusCode == 401 {
            try await login(cfg)
            return try await adminSettings(cfg)
        }
        guard let s = try? JSONDecoder().decode(AdminSettings.self, from: data) else {
            throw APIError.decode
        }
        return s
    }

    static func updateAdminSettings(_ cfg: ServerConfig, retentionDays: Int) async throws {
        guard let u = url(cfg, "/api/admin/settings") else { throw APIError.badURL }
        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["retentionDays": retentionDays])
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 {
            try await login(cfg)
            return try await updateAdminSettings(cfg, retentionDays: retentionDays)
        }
        guard code == 200 else {
            let text = String(data: data, encoding: .utf8) ?? ""
            throw APIError.server("保存失败（HTTP \(code)）" + (text.isEmpty ? "" : "：\(text.prefix(100))"))
        }
    }

    static func adminUsers(_ cfg: ServerConfig) async throws -> [AdminUser] {
        guard let u = url(cfg, "/api/admin/users") else { throw APIError.badURL }
        var req = URLRequest(url: u)
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        if (resp as? HTTPURLResponse)?.statusCode == 401 {
            try await login(cfg)
            return try await adminUsers(cfg)
        }
        guard let list = try? JSONDecoder().decode([AdminUser].self, from: data) else {
            throw APIError.decode
        }
        return list
    }
}
