import Foundation

enum APIClient {

    static func endpoint(_ cfg: ServerConfig, _ action: String) -> URL? {
        var base = cfg.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { return nil }
        if !base.lowercased().hasPrefix("http") { base = "http://" + base }
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + "/api.php?action=" + action)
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

    static func print(cfg: ServerConfig, fileURL: URL, options: PrintOptions) async throws -> PrintResult {
        guard let url = endpoint(cfg, "print") else { throw APIError.badURL }
        let data: Data
        do { data = try Data(contentsOf: fileURL) } catch { throw APIError.server("读取文件失败") }

        let boundary = "----HomePrint" + UUID().uuidString
        var body = Data()
        func write(_ s: String) { if let d = s.data(using: .utf8) { body.append(d) } }

        let filename = fileURL.lastPathComponent
        let ext = fileURL.pathExtension
        write("--\(boundary)\r\n")
        write("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n")
        write("Content-Type: \(mimeType(for: ext))\r\n\r\n")
        body.append(data)
        write("\r\n")

        let fields: [String: String] = [
            "printer": cfg.printer,
            "copies": String(options.copies),
            "color": options.color,
            "page_mode": options.pageMode,
            "reverse": options.reverse ? "1" : "0",
            "page_from": options.pageFrom,
            "page_to": options.pageTo,
            "paper": options.paper,
            "orientation": options.orientation
        ]
        for (k, v) in fields {
            write("--\(boundary)\r\n")
            write("Content-Disposition: form-data; name=\"\(k)\"\r\n\r\n")
            write(v)
            write("\r\n")
        }
        write("--\(boundary)--\r\n")

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 300
        req.setValue(cfg.token, forHTTPHeaderField: "X-Auth-Token")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let (respData, resp) = try await URLSession.shared.upload(for: req, from: body)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw APIError.unauthorized }
        guard let result = try? JSONDecoder().decode(PrintResult.self, from: respData) else {
            throw APIError.server("服务器返回异常（HTTP \(code)）")
        }
        if !result.success {
            throw APIError.server(result.message ?? "打印失败")
        }
        return result
    }

    static func jobs(cfg: ServerConfig) async throws -> JobsResponse {
        guard let url = endpoint(cfg, "jobs") else { throw APIError.badURL }
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        req.setValue(cfg.token, forHTTPHeaderField: "X-Auth-Token")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw APIError.unauthorized }
        guard let r = try? JSONDecoder().decode(JobsResponse.self, from: data) else {
            throw APIError.server("队列读取失败（HTTP \(code)）")
        }
        return r
    }

    static func cancel(cfg: ServerConfig, job: String) async throws -> BasicResponse {
        guard let url = endpoint(cfg, "cancel") else { throw APIError.badURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 30
        req.setValue(cfg.token, forHTTPHeaderField: "X-Auth-Token")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = "job=\(job.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? job)".data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw APIError.unauthorized }
        guard let r = try? JSONDecoder().decode(BasicResponse.self, from: data) else {
            throw APIError.server("取消失败（HTTP \(code)）")
        }
        return r
    }

    static func me(cfg: ServerConfig) async throws -> MeResponse {
        guard let url = endpoint(cfg, "me") else { throw APIError.badURL }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        req.setValue(cfg.token, forHTTPHeaderField: "X-Auth-Token")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard let r = try? JSONDecoder().decode(MeResponse.self, from: data) else {
            throw APIError.server("连接失败（HTTP \(code)）")
        }
        return r
    }
}
