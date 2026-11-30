import Foundation

struct ServerConfig {
    var baseURL: String
    var token: String
    var printer: String

    var isValid: Bool {
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct PrintOptions {
    var copies: Int = 1
    var color: String = "gray"        // gray | color
    var pageMode: String = "all"      // all | odd | even
    var reverse: Bool = false
    var pageFrom: String = ""
    var pageTo: String = ""
    var paper: String = "A4"
    var orientation: String = "portrait"
}

struct PrintResult: Decodable {
    let success: Bool
    let job: String?
    let pages: Int?
    let kept: [Int]?
    let message: String?
}

struct JobItem: Decodable, Identifiable {
    let id: String
    let owner: String?
    let size: Int?
    let printer: String?
}

struct JobsResponse: Decodable {
    let success: Bool
    let jobs: [JobItem]?
    let printer_state: [String: String]?
}

struct BasicResponse: Decodable {
    let success: Bool
    let message: String?
}

struct MeResponse: Decodable {
    let success: Bool
    let auth: Bool
    let max_mb: Int?
    let message: String?
}

enum APIError: LocalizedError {
    case badURL
    case unauthorized
    case server(String)
    case decode

    var errorDescription: String? {
        switch self {
        case .badURL: return "服务器地址不正确，请在设置里填写"
        case .unauthorized: return "访问令牌无效，请检查设置"
        case .server(let msg): return msg
        case .decode: return "服务器返回内容无法解析"
        }
    }
}
