import Foundation

struct ServerConfig {
    var baseURL: String
    var username: String
    var password: String
    var printerURI: String

    var isValid: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct PrintOptions {
    var copies: Int = 1
    var color: Bool = false
    var duplex: String = "one-sided"     // one-sided | two-sided-long-edge | two-sided-short-edge
    var orientation: String = "portrait" // portrait | landscape
    var paperSize: String = "A4"
    var paperType: String = "plain"
    var printScaling: String = "auto-fit"
    var pageRange: String = ""
    var pageSet: String = "all"          // all | odd | even | odd-reverse | even-reverse
    var mirror: Bool = false
}

struct CWPrinter: Decodable, Identifiable {
    let name: String
    let uri: String
    var id: String { uri }
}

struct CWRecord: Decodable, Identifiable {
    let id: Int
    let filename: String
    let printerUri: String?
    let pages: Int
    let status: String
    let isColor: Bool?
    let isDuplex: Bool?
    let jobId: String?
    let createdAt: String
}

struct CWPrintResult: Decodable {
    let jobId: String?
    let pages: Int?
}

struct CWSession: Decodable {
    let username: String?
    let role: String?
}

enum APIError: LocalizedError {
    case badURL
    case unauthorized
    case server(String)
    case decode

    var errorDescription: String? {
        switch self {
        case .badURL: return "服务器地址不正确，请检查设置"
        case .unauthorized: return "登录失败，请检查用户名和密码"
        case .server(let msg): return msg
        case .decode: return "服务器返回内容无法解析"
        }
    }
}
