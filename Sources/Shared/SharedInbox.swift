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

    /// 清理共享目录和当前进程临时目录中过期的分享/打印副本，默认 24 小时
    static func cleanupStale(olderThan interval: TimeInterval = 24 * 3600) {
        let cutoff = Date().addingTimeInterval(-interval)
        if let dir = directory {
            purge(dir, prefixes: nil, before: cutoff)
        }
        purge(FileManager.default.temporaryDirectory,
              prefixes: ["share_", "pending_", "pick_", "split_", "duplex_", "conv_", "upload_", "history_"],
              before: cutoff)
    }

    private static func purge(_ dir: URL, prefixes: [String]?, before cutoff: Date) {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        for name in names {
            if let prefixes, !prefixes.contains(where: { name.hasPrefix($0) }) { continue }
            let url = dir.appendingPathComponent(name)
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
                  let date = values.contentModificationDate,
                  date < cutoff else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }
}
