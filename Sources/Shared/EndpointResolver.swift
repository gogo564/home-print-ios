import Foundation

/// 内网 / 外网双地址自动切换：
/// 内网可达时用内网（不走公网、更快），否则回退外网。
/// 最终生效地址始终写回 "server"，其他页面无需改动。
enum EndpointResolver {
    static let lanKey = "lanServer"
    static let wanKey = "wanServer"
    static let zoneKey = "activeZone"
    static let activeKey = "server"
    static let autoKey = "autoSwitch"

    /// 同一时刻只探测一次，避免启动时多个页面重复探测
    private static var lastResolvedAt: Date?

    private static var store: UserDefaults { SharedDefaults.store }

    // MARK: - 迁移

    /// 旧版只有一个地址，按私有网段判断搬进内网或外网
    static func migrateLegacyIfNeeded() {
        let d = store
        let lan = trimmed(d.string(forKey: lanKey))
        let wan = trimmed(d.string(forKey: wanKey))
        guard lan.isEmpty, wan.isEmpty else { return }
        let legacy = trimmed(d.string(forKey: activeKey))
        guard !legacy.isEmpty else { return }
        if isPrivateHost(legacy) {
            d.set(APIClient.normalize(legacy), forKey: lanKey)
        } else {
            d.set(APIClient.normalize(legacy), forKey: wanKey)
        }
        d.synchronize()
    }

    // MARK: - 读取状态

    static var lanAddress: String { trimmed(store.string(forKey: lanKey)) }
    static var wanAddress: String { trimmed(store.string(forKey: wanKey)) }

    static var activeServer: String { trimmed(store.string(forKey: activeKey)) }

    static var activeZone: String { store.string(forKey: zoneKey) ?? "wan" }

    static var autoSwitch: Bool {
        get {
            if let v = store.object(forKey: autoKey) as? Bool { return v }
            return true
        }
        set { store.set(newValue, forKey: autoKey) }
    }

    /// 是否配置了双地址（决定界面上是否显示内网/外网标识）
    static var hasLan: Bool { !lanAddress.isEmpty }

    // MARK: - 解析

    /// 选出可用地址并写回 "server"，返回生效地址
    @discardableResult
    static func resolve(force: Bool = false) async -> String {
        migrateLegacyIfNeeded()

        if !force, let t = lastResolvedAt, Date().timeIntervalSince(t) < 3, !activeServer.isEmpty {
            return activeServer
        }

        let lan = lanAddress
        let wan = wanAddress

        if lan.isEmpty {
            let base = !wan.isEmpty ? wan : activeServer
            lastResolvedAt = Date()
            return activate(base, zone: "wan") ?? base
        }

        if !autoSwitch {
            if activeZone == "lan" {
                lastResolvedAt = Date()
                return activate(lan, zone: "lan") ?? lan
            }
            if !wan.isEmpty {
                lastResolvedAt = Date()
                return activate(wan, zone: "wan") ?? wan
            }
            lastResolvedAt = Date()
            return activate(lan, zone: "lan") ?? lan
        }

        if await reachable(lan) {
            lastResolvedAt = Date()
            return activate(lan, zone: "lan") ?? lan
        }
        if !wan.isEmpty {
            lastResolvedAt = Date()
            return activate(wan, zone: "wan") ?? wan
        }
        lastResolvedAt = Date()
        return activate(lan, zone: "lan") ?? lan
    }

    @discardableResult
    private static func activate(_ raw: String, zone: String) -> String? {
        let value = APIClient.normalize(raw)
        guard !value.isEmpty else { return nil }
        let d = store
        if d.string(forKey: activeKey) != value {
            d.set(value, forKey: activeKey)
        }
        if d.string(forKey: zoneKey) != zone {
            d.set(zone, forKey: zoneKey)
        }
        return value
    }

    // MARK: - 探测

    /// 内网探测：只要求能在 1.2 秒内拿到任意 HTTP 响应（401 也算通）
    private static func reachable(_ base: String, timeout: TimeInterval = 1.2) async -> Bool {
        let normalized = APIClient.normalize(base)
        guard !normalized.isEmpty, let url = URL(string: normalized + "/api/session") else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        req.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (_, resp) = try await URLSession.shared.data(for: req)
            return resp is HTTPURLResponse
        } catch {
            return false
        }
    }

    // MARK: - 工具

    private static func trimmed(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 判断是否为局域网地址（192.168 / 10 / 172.16-31 / localhost）
    static func isPrivateHost(_ raw: String) -> Bool {
        var s = raw.lowercased()
        if let r = s.range(of: "://") { s = String(s[r.upperBound...]) }
        let hostPart = s.split(separator: "/").first.map(String.init) ?? s
        let host = hostPart.split(separator: ":").first.map(String.init) ?? hostPart
        if host == "localhost" || host == "127.0.0.1" { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        if parts[0] == 10 { return true }
        if parts[0] == 192 && parts[1] == 168 { return true }
        if parts[0] == 172 && (16...31).contains(parts[1]) { return true }
        return false
    }
}
