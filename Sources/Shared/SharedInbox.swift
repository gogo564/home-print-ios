import Foundation

/// 分享扩展 → 主 App 的文件中转。
/// 依赖 App Group 共享容器；TrollStore 安装可正常创建，普通侧载会拿到 nil。
enum SharedInbox {
    private static let folderName = "PendingPrint"

    static var directory: URL? {
        guard let base = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: SharedDefaults.appGroupID
        ) else { return nil }
        let dir = base.appendingPathComponent(folderName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    static var isAvailable: Bool { directory != nil }

    /// 扩展侧：把文件放进共享目录，返回是否成功
    @discardableResult
    static func stage(_ url: URL) -> Bool {
        guard let dir = directory else { return false }
        let name = "\(UUID().uuidString.prefix(8))_\(url.lastPathComponent)"
        let dest = dir.appendingPathComponent(name)
        do {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: url, to: dest)
            return true
        } catch {
            return false
        }
    }

    /// 主 App 侧：取出全部待打印文件，移动到临时目录避免共享目录被清
    static func takeAll() -> [URL] {
        guard let dir = directory,
              let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else {
            return []
        }
        var result: [URL] = []
        for name in names.sorted() {
            let src = dir.appendingPathComponent(name)
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("pending_\(UUID().uuidString.prefix(8))_\(name)")
            do {
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: src, to: dest)
                result.append(dest)
            } catch {
                try? FileManager.default.removeItem(at: src)
            }
        }
        return result
    }
}
