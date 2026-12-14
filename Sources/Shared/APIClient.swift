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

    static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "pdf": return "application/pdf"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "heic": return "image/heic"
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

    struct UploadFile {
        let name: String
        let mime: String
        let data: Data
    }

    static func multipart(boundary: String,
                          fields: [(String, String)],
                          files: [(String, UploadFile)]) -> Data {
        var body = Data()
        func write(_ s: String) { if let d = s.data(using: .utf8) { body.append(d) } }
        for (k, v) in fields {
            write("--\(boundary)\r\n")
            write("Content-Disposition: form-data; name=\"\(k)\"\r\n\r\n")
            write(v)
            write("\r\n")
        }
        for (field, f) in files {
            write("--\(boundary)\r\n")
            write("Content-Disposition: form-data; name=\"\(field)\"; filename=\"\(f.name)\"\r\n")
            write("Content-Type: \(f.mime)\r\n\r\n")
            body.append(f.data)
            write("\r\n")
        }
        write("--\(boundary)--\r\n")
        return body
    }

    // MARK: - CSRF / 请求

    /// 登录响应里拿到的 CSRF，Cookie 尚未刷新时兜底使用
    private static var cachedCSRF: String?

    static func csrfToken(for url: URL) -> String {
        if let c = HTTPCookieStorage.shared.cookies(for: url)?
            .first(where: { $0.name == "csrf_token" }), !c.value.isEmpty {
            return c.value
        }
        return cachedCSRF ?? ""
    }

    private static func parseCSRF(_ header: String) -> String? {
        guard let r = header.range(of: "csrf_token=") else { return nil }
        let rest = header[r.upperBound...]
        let value = rest.prefix(while: { $0 != ";" && $0 != "," })
        return value.isEmpty ? nil : String(value)
    }

    /// 所有非 GET 请求自动补 X-CSRF-Token
    private static func authorized(_ request: URLRequest) -> URLRequest {
        var req = request
        guard let url = req.url else { return req }
        if (req.httpMethod ?? "GET").uppercased() != "GET" {
            let token = csrfToken(for: url)
            if !token.isEmpty {
                req.setValue(token, forHTTPHeaderField: "X-CSRF-Token")
            }
        }
        return req
    }

    /// 统一发送：自动带 CSRF，遇到 401/403 重新登录后重试一次
    static func send(_ request: URLRequest, cfg: ServerConfig) async throws -> (Data, Int) {
        var (data, resp) = try await URLSession.shared.data(for: authorized(request))
        var code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if (code == 401 || code == 403), request.url?.path != "/api/login" {
            try await login(cfg)
            (data, resp) = try await URLSession.shared.data(for: authorized(request))
            code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        }
        return (data, code)
    }

    /// 从文件上传（不把大文件读进内存），遇 401/403 重新登录后重试一次
    static func sendUpload(_ request: URLRequest, file: URL, cfg: ServerConfig) async throws -> (Data, Int) {
        var (data, resp) = try await URLSession.shared.upload(for: authorized(request), fromFile: file)
        var code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if (code == 401 || code == 403), request.url?.path != "/api/login" {
            try await login(cfg)
            (data, resp) = try await URLSession.shared.upload(for: authorized(request), fromFile: file)
            code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        }
        return (data, code)
    }

    // MARK: - 登录

    static func login(_ cfg: ServerConfig) async throws {
        guard let u = url(cfg, "/api/login") else { throw APIError.badURL }
        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: [
            "username": cfg.username.trimmingCharacters(in: .whitespacesAndNewlines),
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
        if let http = resp as? HTTPURLResponse,
           let sc = http.value(forHTTPHeaderField: "Set-Cookie"),
           let t = parseCSRF(sc) {
            cachedCSRF = t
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

    // MARK: - 合并（发票 / 身份证）

    static func compose(_ cfg: ServerConfig,
                        mode: String,
                        paper: String?,
                        files: [UploadFile]) async throws -> Data {
        guard let u = url(cfg, "/api/compose") else { throw APIError.badURL }
        var fields: [(String, String)] = [("mode", mode)]
        if let paper = paper { fields.append(("paper", paper)) }
        let boundary = "----CW" + UUID().uuidString
        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = multipart(boundary: boundary,
                                 fields: fields,
                                 files: files.map { ("files", $0) })
        let (data, code) = try await send(req, cfg: cfg)
        guard code == 200, !data.isEmpty else {
            throw APIError.server("合并失败（HTTP \(code)）")
        }
        return data
    }

    // MARK: - 打印

    static func print(_ cfg: ServerConfig, fileURL: URL, options: PrintOptions) async throws -> CWPrintResult {
        try await ensureLogin(cfg)
        let (pdfURL, name) = try await preparePDFFile(cfg, fileURL: fileURL, options: options)
        if options.pageSet == "odd-reverse" {
            let dst = FileManager.default.temporaryDirectory
                .appendingPathComponent("duplex_oddrev_\(UUID().uuidString).pdf")
            defer { try? FileManager.default.removeItem(at: dst) }
            try PageTools.extract(pdfURL, to: dst, odd: true, descending: true)
            var serverOptions = options
            serverOptions.pageSet = "all"
            return try await submitPrintFile(cfg, fileURL: dst, filename: name, options: serverOptions)
        }
        return try await submitPrintFile(cfg, fileURL: pdfURL, filename: name, options: options)
    }

    static func printPDF(_ cfg: ServerConfig, data: Data, filename: String, options: PrintOptions) async throws -> CWPrintResult {
        try await ensureLogin(cfg)
        return try await submitPrint(cfg, data: data, filename: filename, options: options)
    }

    /// 仅准备 PDF（需要时先转换），供手动双面等需要同一份文档多次提交的场景
    static func preparePDF(_ cfg: ServerConfig, fileURL: URL, options: PrintOptions) async throws -> (Data, String) {
        let (url, name) = try await preparePDFFile(cfg, fileURL: fileURL, options: options)
        return (try Data(contentsOf: url), name)
    }

    /// 准备成 PDF 文件（不读入内存）。返回的临时文件由调用方在使用后清理
    static func preparePDFFile(_ cfg: ServerConfig, fileURL: URL, options: PrintOptions) async throws -> (URL, String) {
        try await ensureLogin(cfg)
        let name = fileURL.lastPathComponent
        let ext = fileURL.pathExtension
        guard ext.lowercased() != "pdf" else { return (fileURL, name) }
        let src = try Data(contentsOf: fileURL)
        let pdf = try await convert(cfg, data: src, filename: name, ext: ext,
                                   orientation: options.orientation, paper: options.paperSize)
        let pdfName = (name as NSString).deletingPathExtension + ".pdf"
        let dst = FileManager.default.temporaryDirectory
            .appendingPathComponent("conv_\(UUID().uuidString)_\(pdfName)")
        try pdf.write(to: dst)
        return (dst, pdfName)
    }

    static func convert(_ cfg: ServerConfig,
                        data: Data,
                        filename: String,
                        ext: String,
                        orientation: String,
                        paper: String) async throws -> Data {
        guard let u = url(cfg, "/api/convert") else { throw APIError.badURL }
        let boundary = "----CW" + UUID().uuidString
        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.httpBody = multipart(boundary: boundary,
                                 fields: [("orientation", orientation), ("paper_size", paper)],
                                 files: [("file", UploadFile(name: filename, mime: mimeType(for: ext), data: data))])
        let (out, code) = try await send(req, cfg: cfg)
        guard code == 200, !out.isEmpty else {
            throw APIError.server("文档转换失败（HTTP \(code)）")
        }
        return out
    }

    private static func printFields(_ cfg: ServerConfig, options: PrintOptions) -> [(String, String)] {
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
        return fields
    }

    private static func submitPrint(_ cfg: ServerConfig,
                                    data: Data,
                                    filename: String,
                                    options: PrintOptions) async throws -> CWPrintResult {
        guard let u = url(cfg, "/api/print") else { throw APIError.badURL }
        let fields = printFields(cfg, options: options)

        let boundary = "----CW" + UUID().uuidString
        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.httpBody = multipart(boundary: boundary,
                                 fields: fields,
                                 files: [("file", UploadFile(name: filename, mime: "application/pdf", data: data))])

        let (out, code) = try await send(req, cfg: cfg)
        guard code == 200, let result = try? JSONDecoder().decode(CWPrintResult.self, from: out) else {
            let text = String(data: out, encoding: .utf8) ?? ""
            throw APIError.server("打印失败（HTTP \(code)）" + (text.isEmpty ? "" : "：\(text.prefix(120))"))
        }
        return result
    }

    /// 从文件提交打印：multipart 边写临时文件边上传，大文件不占内存（分享扩展不会因内存被杀）
    static func submitPrintFile(_ cfg: ServerConfig,
                                fileURL: URL,
                                filename: String,
                                options: PrintOptions) async throws -> CWPrintResult {
        guard let u = url(cfg, "/api/print") else { throw APIError.badURL }
        let fields = printFields(cfg, options: options)
        let boundary = "----CW" + UUID().uuidString

        let bodyURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("upload_\(UUID().uuidString).multipart")
        FileManager.default.createFile(atPath: bodyURL.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: bodyURL) }

        let outHandle = try FileHandle(forWritingTo: bodyURL)
        var head = ""
        for (k, v) in fields {
            head += "--\(boundary)\r\n"
            head += "Content-Disposition: form-data; name=\"\(k)\"\r\n\r\n"
            head += v + "\r\n"
        }
        head += "--\(boundary)\r\n"
        head += "Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n"
        head += "Content-Type: application/pdf\r\n\r\n"
        try outHandle.write(contentsOf: Data(head.utf8))

        let inHandle = try FileHandle(forReadingFrom: fileURL)
        while let chunk = try inHandle.read(upToCount: 1 << 20), !chunk.isEmpty {
            try outHandle.write(contentsOf: chunk)
        }
        try? inHandle.close()
        try outHandle.write(contentsOf: Data("\r\n--\(boundary)--\r\n".utf8))
        try outHandle.close()

        var req = URLRequest(url: u)
        req.httpMethod = "POST"
        req.timeoutInterval = 600
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let (out, code) = try await sendUpload(req, file: bodyURL, cfg: cfg)
        guard code == 200, let result = try? JSONDecoder().decode(CWPrintResult.self, from: out) else {
            let text = String(data: out, encoding: .utf8) ?? ""
            throw APIError.server("打印失败（HTTP \(code)）" + (text.isEmpty ? "" : "：\(text.prefix(120))"))
        }
        return result
    }

    // MARK: - 记录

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

    /// 下载记录对应的原始 PDF 到临时文件（不在内存里放大文件）
    static func recordFileURL(_ cfg: ServerConfig, id: Int) async throws -> URL {
        guard let u = url(cfg, "/api/print-records/\(id)/file") else { throw APIError.badURL }
        try await ensureLogin(cfg)
        var req = URLRequest(url: u)
        req.timeoutInterval = 300

        var (tmp, resp) = try await URLSession.shared.download(for: authorized(req))
        var code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 {
            try await login(cfg)
            (tmp, resp) = try await URLSession.shared.download(for: authorized(req))
            code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        }
        guard code == 200 else { throw APIError.server("下载失败（HTTP \(code)）") }

        let name = resp.suggestedFilename ?? "record-\(id).pdf"
        let dst = FileManager.default.temporaryDirectory
            .appendingPathComponent("history_\(id)_\(name)")
        try? FileManager.default.removeItem(at: dst)
        try FileManager.default.moveItem(at: tmp, to: dst)
        return dst
    }
}
