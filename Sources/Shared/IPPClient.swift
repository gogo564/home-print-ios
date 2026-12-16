import Foundation

enum IPPError: LocalizedError {
    case unreachable
    case http(Int)
    case status(String)

    var errorDescription: String? {
        switch self {
        case .unreachable:
            return "连接不上打印服务（队列和取消仅在同一个局域网内可用）"
        case .http(let code):
            return "打印服务返回 HTTP \(code)"
        case .status(let text):
            return text
        }
    }
}

struct CUPSJob: Identifiable {
    let id: Int
    var name: String = ""
    var user: String = ""
    var state: Int = 3
    var pages: Int = 0

    var stateText: String {
        switch state {
        case 3: return "排队中"
        case 4: return "已暂停"
        case 5: return "打印中"
        case 6: return "已停止"
        case 7: return "已取消"
        case 8: return "已中止"
        case 9: return "已完成"
        default: return "状态 \(state)"
        }
    }

    var isActive: Bool { state == 5 || state == 6 }
}

/// 直接和 CUPS 的 IPP 接口通信：查看队列、取消任务（不依赖 cups-web）
enum IPPClient {

    static func cupsBase(_ cfg: ServerConfig) -> URL? {
        guard let u = URL(string: cfg.baseURL), let host = u.host, !host.isEmpty else { return nil }
        var c = URLComponents()
        c.scheme = "http"
        c.host = host
        c.port = 631
        return c.url
    }

    static func printerPath(_ cfg: ServerConfig) -> String {
        if let u = URL(string: cfg.printerURI), u.path.hasPrefix("/printers/"), u.path.count > 10 {
            return u.path
        }
        return "/printers/M1213nf"
    }

    static func printerURI(_ cfg: ServerConfig) -> String {
        guard let base = cupsBase(cfg) else { return cfg.printerURI }
        return base.absoluteString + printerPath(cfg)
    }

    // MARK: - 编码

    private static func be16(_ v: Int) -> [UInt8] {
        [UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
    }

    private static func be32(_ v: Int) -> [UInt8] {
        [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
    }

    private static func attr(_ tag: UInt8, _ name: String, _ value: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [tag]
        out += be16(name.utf8.count)
        out += Array(name.utf8)
        out += be16(value.count)
        out += value
        return out
    }

    private static func post(_ cfg: ServerConfig, body: [UInt8]) async throws -> Data {
        guard let base = cupsBase(cfg),
              let url = URL(string: base.absoluteString + printerPath(cfg)) else {
            throw IPPError.unreachable
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/ipp", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data(body)
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else { throw IPPError.http(code) }
            return data
        } catch let e as IPPError {
            throw e
        } catch {
            throw IPPError.unreachable
        }
    }

    private static func commonAttrs(_ cfg: ServerConfig) -> [UInt8] {
        var body: [UInt8] = [0x01]
        body += attr(0x47, "attributes-charset", Array("utf-8".utf8))
        body += attr(0x48, "attributes-natural-language", Array("en".utf8))
        body += attr(0x45, "printer-uri", Array(printerURI(cfg).utf8))
        return body
    }

    // MARK: - 接口

    static func jobs(_ cfg: ServerConfig) async throws -> [CUPSJob] {
        var body: [UInt8] = [0x02, 0x00, 0x00, 0x0A, 0x00, 0x00, 0x00, 0x01]
        body += commonAttrs(cfg)
        body += attr(0x44, "which-jobs", Array("not-completed".utf8))
        let wanted = ["job-id", "job-name", "job-state",
                      "job-originating-user-name", "job-impressions-completed"]
        for (index, name) in wanted.enumerated() {
            body += attr(0x44, index == 0 ? "requested-attributes" : "", Array(name.utf8))
        }
        body += [0x03]
        let data = try await post(cfg, body: body)
        return parseJobs(data)
    }

    static func cancel(_ cfg: ServerConfig, jobId: Int) async throws {
        var body: [UInt8] = [0x02, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00, 0x01]
        body += commonAttrs(cfg)
        body += attr(0x21, "job-id", be32(jobId))
        if !cfg.username.isEmpty {
            body += attr(0x42, "requesting-user-name", Array(cfg.username.utf8))
        }
        body += [0x03]
        let data = try await post(cfg, body: body)
        let bytes = [UInt8](data)
        let status = bytes.count >= 4 ? (Int(bytes[2]) << 8) | Int(bytes[3]) : -1
        switch status {
        case 0x0000:
            return
        case 0x0404:
            // 任务已经被取消/已完成，视为取消成功
            return
        default:
            let text = parseStatusMessage(data)
            throw IPPError.status(text.isEmpty ? "取消失败（IPP 状态 \(status)）" : text)
        }
    }

    /// 读取 IPP 响应里的 status-message，方便定位失败原因
    static func parseStatusMessage(_ data: Data) -> String {
        let bytes = [UInt8](data)
        var index = 8
        while index < bytes.count {
            let tag = bytes[index]
            index += 1
            if tag == 0x03 { break }
            if tag < 0x10 { continue }
            guard index + 1 < bytes.count else { break }
            let nameLen = (Int(bytes[index]) << 8) | Int(bytes[index + 1])
            index += 2
            guard index + nameLen + 1 < bytes.count else { break }
            let name = String(decoding: bytes[index..<(index + nameLen)], as: UTF8.self)
            index += nameLen
            let valueLen = (Int(bytes[index]) << 8) | Int(bytes[index + 1])
            index += 2
            guard index + valueLen <= bytes.count else { break }
            let value = String(decoding: bytes[index..<(index + valueLen)], as: UTF8.self)
            index += valueLen
            if name == "status-message" || name == "detailed-status-message" {
                return value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return ""
    }

    // MARK: - 解析

    static func parseJobs(_ data: Data) -> [CUPSJob] {
        let bytes = [UInt8](data)
        guard bytes.count > 8 else { return [] }
        var index = 8
        var jobs: [CUPSJob] = []
        var current: [String: Any] = [:]
        var inJobGroup = false

        func flush() {
            guard let id = current["job-id"] as? Int else { return }
            var job = CUPSJob(id: id)
            job.name = current["job-name"] as? String ?? "任务 \(id)"
            job.user = current["job-originating-user-name"] as? String ?? ""
            job.state = current["job-state"] as? Int ?? 3
            job.pages = current["job-impressions-completed"] as? Int ?? 0
            jobs.append(job)
        }

        while index < bytes.count {
            let tag = bytes[index]
            index += 1
            if tag == 0x03 { break }
            if tag >= 0x01 && tag <= 0x0F {
                if tag == 0x02 {
                    flush()
                    current = [:]
                    inJobGroup = true
                }
                continue
            }
            guard index + 1 < bytes.count else { break }
            let nameLen = (Int(bytes[index]) << 8) | Int(bytes[index + 1])
            index += 2
            guard index + nameLen + 1 < bytes.count else { break }
            let name = String(decoding: bytes[index..<(index + nameLen)], as: UTF8.self)
            index += nameLen
            let valLen = (Int(bytes[index]) << 8) | Int(bytes[index + 1])
            index += 2
            guard index + valLen <= bytes.count else { break }
            let value = Array(bytes[index..<(index + valLen)])
            index += valLen
            guard nameLen > 0, inJobGroup else { continue }
            switch name {
            case "job-id", "job-state", "job-impressions-completed":
                if value.count >= 4 {
                    let number = (Int(value[0]) << 24) | (Int(value[1]) << 16)
                        | (Int(value[2]) << 8) | Int(value[3])
                    current[name] = number
                }
            case "job-name", "job-originating-user-name":
                current[name] = String(decoding: value, as: UTF8.self)
            default:
                break
            }
        }
        flush()
        return jobs
    }
}
