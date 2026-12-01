import Foundation

/// 主 App 与分享扩展共用的设置存储（App Group）。
/// 没有 App Group 权限时自动退回标准 UserDefaults，不影响旧行为。
enum SharedDefaults {
    static let appGroupID = "group.com.gogo564.homeprint"

    /// 当前进程是否真的拿到了 App Group 容器
    static let isGroupAvailable: Bool = {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) != nil
    }()

    static let store: UserDefaults = {
        if isGroupAvailable, let d = UserDefaults(suiteName: appGroupID) {
            return d
        }
        return .standard
    }()

    private static let keys = ["server", "username", "password", "printerURI",
                               "lanServer", "wanServer", "autoSwitch", "activeZone"]

    /// 只由主 App 调用：把旧版存在标准 UserDefaults 里的设置迁移到 App Group。
    /// 扩展不参与迁移，避免把扩展里旧的错误密码覆盖到共享存储。
    static func migrateFromStandardIfNeeded() {
        guard isGroupAvailable else { return }
        let standard = UserDefaults.standard
        let group = store
        for key in keys {
            guard group.object(forKey: key) == nil,
                  let value = standard.object(forKey: key) else { continue }
            group.set(value, forKey: key)
        }
        group.synchronize()
    }
}
