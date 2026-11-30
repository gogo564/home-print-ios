import Foundation

/// 直接对接 1180 的 cups-web 接口
enum APIClient {

    static func normalize(_ raw: String) -> String {
        var base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { return "" }
        if !base.lowercased().hasPrefix("http") { base = "http://" + base }
        while base.hasSuffix("/") { base.removeLast() }
        return base
    }

    static func url(_ cfg: ServerConfig, _ path: String) -> URL? {
        let base = normalize(cfg.baseURL)
        if base.isEmpty { return nil }
        return URL(string: base + path)
    }

    private static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "pdf": return "application/pdf"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "doc": return "application/msword"
        case "docx": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        case "xls": return "application/vnd.ms-excel"
        case "xlsx": return "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
        case "ppt": return "application/vnd.ms-powerpoint"
        case "pptx": return "application/vnd.openxmlformats-officedocument.presentationml.presentation"
        case "txt": return "text/plain"
        default: return "application/octet-stream"
        }
    }

    private static func multipart(boundary: String,
                                  fields: [(String, String)],
                                  fileField: String,
                                  filename: String,
                                  fileMime: String,
                                  fileData: Data) -> Data {
        var body = Data()
        func write(_ s: String) { if let d = s.data(using: .utf8) { body.append(d) } }
        for (k, v) in fields {
            write("--\(boundary)\r\n")
            write("Content-Disposition: form-data; name=\"\(k)\"\r\n\r\n")
            write(v)
            write("\r\n")
        }
        write("--\(boundary)\r\n")
        write("Content-Disposition: form-data; name=\"\(fileField)\"; filename=\"\(filename)\"\r\n")
        write("Content-Type: \(fileMime)\r\n\r\n")
        body.append(fileData)
        write("\r\n")
        write("--\(boundary)--\r\n")
        return body
    }

    // MARK: - 登录

    static func login(_ cfg: ServerConfig) async throws {
        guard let u = url(cfg, "/api/login") else { throw APIError.badURL }
        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "username": cfg.username,
            "password": cfg.password
        ])
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code != 200 {
            var msg = "登录失败（HTTP \(code)）"
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let e = obj["error"] as? String, !e.isEmpty {
                msg = e
            }
            throw APIError.server(msg)
        }
    }

    static func ensureLogin(_ cfg: ServerConfig) async throws {
        guard let u = url(cfg, "/api/session") else { throw APIError.badURL }
        var req = URLRequest(url: u)
        req.timeoutInterval = 20
        let (_, resp) = try await URLSession.shared.data(for: req)
        if (resp as? HTTPURLResponse)?.statusCode == 200 { return }
        try await login(cfg)
    }

    // MARK: - 打印机

    static func printers(_ cfg: ServerConfig) async throws -> [CWPrinter] {
        guard let u = url(cfg, "/api/printers") else { throw APIError.badURL }
        var req = URLRequest(url: u)
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        if (resp as? HTTPURLResponse)?.statusCode == 401 {
            try await login(cfg)
            return try await printers(cfg)
        }
        guard let list = try? JSONDecoder().decode([CWPrinter].self, from: data) else {
            throw APIError.decode
        }
        return list
    }

    // MARK: - 打印

    static func print(_ cfg: ServerConfig, fileURL: URL, options: PrintOptions) async throws -> CWPrintResult {
        try await ensureLogin(cfg)

        var data = try Data(contentsOf: fileURL)
        var name = fileURL.lastPathComponent
        var ext = fileURL.pathExtension

        if ext.lowercased() != "pdf" {
            guard let cu = url(cfg, "/api/convert") else { throw APIError.badURL }
            let boundary = "----CW" + UUID().uuidString
            var req = URLRequest(url: cu)
            req.httpMethod = "POST"
            req.timeoutInterval = 300
            req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            req.httpBody = multipart(boundary: boundary,
                                     fields: [("orientation", options.orientation),
                                              ("paper_size", options.paperSize)],
                                     fileField: "file",
                                     filename: name,
                                     fileMime: mimeType(for: ext),
                                     fileData: data)
            let (out, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 {
                try await login(cfg)
                return try await print(cfg, fileURL: fileURL, options: options)
            }
            guard code == 200, !out.isEmpty else {
                throw APIError.server("文档转换失败（HTTP \(code)）")
            }
            data = out
            name = (name as NSString).deletingPathExtension + ".pdf"
            ext = "pdf"
        }

        guard let pu = url(cfg, "/api/print") else { throw APIError.badURL }
        var fields: [(String, String)] = [
            ("printer", cfg.printerURI),
            ("copies", String(options.copies)),
            ("color", options.color ? "true" : "false"),
            ("duplex", options.duplex),
            ("orientation", options.orientation),
            ("paper_size", options.paperSize),
            ("paper_type", options.paperType),
            ("print_scaling", options.printScaling)
        ]
        let range = options.pageRange.trimmingCharacters(in: .whitespacesAndNewlines)
        if !range.isEmpty { fields.append(("page_range", range)) }
        if options.pageSet != "all" { fields.append(("page_set", options.pageSet)) }
        if options.mirror { fields.append(("mirror", "true")) }

        let boundary = "----CW" + UUID().uuidString
        var req = URLRequest(url: pu)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = multipart(boundary: boundary,
                                 fields: fields,
                                 fileField: "file",
                                 filename: name,
                                 fileMime: mimeType(for: ext),
                                 fileData: data)

        let (out, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 {
            try await login(cfg)
            return try await print(cfg, fileURL: fileURL, options: options)
        }
        guard code == 200, let result = try? JSONDecoder().decode(CWPrintResult.self, from: out) else {
            let text = String(data: out, encoding: .utf8) ?? ""
            throw APIError.server("打印失败（HTTP \(code)）" + (text.isEmpty ? "" : "：\(text.prefix(120))"))
        }
        return result
    }

    // MARK: - 打印记录

    static func records(_ cfg: ServerConfig) async throws -> [CWRecord] {
        guard let u = url(cfg, "/api/print-records") else { throw APIError.badURL }
        var req = URLRequest(url: u)
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        if (resp as? HTTPURLResponse)?.statusCode == 401 {
            try await login(cfg)
            return try await records(cfg)
        }
        guard let list = try? JSONDecoder().decode([CWRecord].self, from: data) else {
            throw APIError.decode
        }
        return list
    }

    static func session(_ cfg: ServerConfig) async throws -> CWSession {
        guard let u = url(cfg, "/api/session") else { throw APIError.badURL }
        var req = URLRequest(url: u)
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        if (resp as? HTTPURLResponse)?.statusCode == 401 {
            try await login(cfg)
            return try await session(cfg)
        }
        guard let s = try? JSONDecoder().decode(CWSession.self, from: data) else {
            throw APIError.decode
        }
        return s
    }
}
