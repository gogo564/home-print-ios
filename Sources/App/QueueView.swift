import SwiftUI

struct RecordsView: View {
    @AppStorage("server", store: SharedDefaults.store) private var server = ""
    @AppStorage("username", store: SharedDefaults.store) private var username = "admin"
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = "http://localhost:631/printers/M1213nf"

    @State private var records: [CWRecord] = []
    @State private var message = ""
    @State private var loading = false
    @State private var busyId: Int?
    @State private var sheet: RecordSheet?
    @State private var pendingPrintURL: URL?
    @State private var printRequest: PrintRequest?

    private struct PrintRequest: Identifiable {
        let id = UUID()
        let urls: [URL]
    }

    private struct RecordSheet: Identifiable {
        let id: Int
        let url: URL
        let name: String
    }

    /// 手动双面的两条记录合并成一行显示
    private struct RecordGroup: Identifiable {
        let id: Int
        let first: CWRecord
        let second: CWRecord?
        var pages: Int { first.pages + (second?.pages ?? 0) }
        var isPair: Bool { second != nil }
    }

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("最近打印")) {
                    if loading && records.isEmpty {
                        Text("读取中…").foregroundColor(.secondary)
                    } else if records.isEmpty {
                        Text("暂无记录").foregroundColor(.secondary)
                    } else {
                        ForEach(groups) { g in
                            row(g)
                        }
                    }
                }

                if !message.isEmpty {
                    Section {
                        Text(message).font(.footnote).foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("打印记录")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if loading {
                        ProgressView()
                    } else {
                        Button("刷新") { load() }
                    }
                }
            }
            .onAppear { load() }
            .fullScreenCover(item: $printRequest) { req in
                NavigationView {
                    PrintView(
                        startMode: "standard",
                        isRoot: false,
                        showModePicker: false,
                        initialFiles: req.urls
                    )
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button("关闭") { printRequest = nil }
                        }
                    }
                }
            }
            .sheet(item: $sheet, onDismiss: openPendingPrintIfNeeded) { item in
                NavigationView {
                    FilePreviewScreen(url: item.url)
                        .navigationTitle(item.name)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarLeading) {
                                Button("完成") { sheet = nil }
                            }
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button {
                                    // 先关预览，等 sheet 完全收起后再打开打印页，保证文件随本次请求一起传入
                                    pendingPrintURL = item.url
                                    sheet = nil
                                } label: {
                                    Label("打印", systemImage: "printer")
                                }
                            }
                        }
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ g: RecordGroup) -> some View {
        Button {
            preview(g)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(displayName(g.first)).lineLimit(1).foregroundColor(.primary)
                    HStack(spacing: 6) {
                        Text(g.isPair ? "\(g.pages) 页（双面）" : "\(g.pages) 页")
                        Text(g.first.status)
                        if g.first.isColor == true { Text("彩色") }
                        if g.isPair { Text("手动双面") }
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                    Text(displayTime(g.first.createdAt))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if busyId == g.id {
                    ProgressView()
                } else {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 18))
                        .foregroundColor(.accentColor)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func cfg() -> ServerConfig {
        ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
    }

    private func displayTime(_ iso: String) -> String {
        if let d = parseTime(iso) {
            let out = DateFormatter()
            out.dateFormat = "MM-dd HH:mm"
            return out.string(from: d)
        }
        return iso.replacingOccurrences(of: "T", with: " ").replacingOccurrences(of: "Z", with: "")
    }

    private func parseTime(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: iso) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: iso)
    }

    /// 手动双面两趟的文件名带 .d1/.d2 标记，展示时去掉
    private func displayName(_ r: CWRecord) -> String {
        let n = r.filename
        if n.hasSuffix(".d1") || n.hasSuffix(".d2") {
            return String(n.dropLast(3))
        }
        return n
    }

    private func withinWindow(_ a: CWRecord, _ b: CWRecord) -> Bool {
        if let da = parseTime(a.createdAt), let db = parseTime(b.createdAt) {
            return abs(da.timeIntervalSince(db)) <= 300
        }
        return a.createdAt == b.createdAt
    }

    /// 新记录按 .d1/.d2 精确配对；旧记录没有标记时退化为
    /// 「同名 + 页数互补（差 0~1）+ 5 分钟内」的推断
    private func canPair(_ a: CWRecord, _ b: CWRecord) -> Bool {
        guard (a.printerUri ?? "") == (b.printerUri ?? ""), a.pages > 0, b.pages > 0 else { return false }
        let an = a.filename
        let bn = b.filename
        let marked = (an.hasSuffix(".d1") && bn.hasSuffix(".d2")) || (an.hasSuffix(".d2") && bn.hasSuffix(".d1"))
        if marked {
            return displayName(a) == displayName(b) && withinWindow(a, b)
        }
        guard an == bn, abs(a.pages - b.pages) <= 1 else { return false }
        return withinWindow(a, b)
    }

    /// 只有时间上相邻的两条才可能是一次手动双面的两趟，避免同名重复打印时错配
    private var groups: [RecordGroup] {
        let ordered = records.sorted {
            (parseTime($0.createdAt) ?? .distantPast) < (parseTime($1.createdAt) ?? .distantPast)
        }
        var out: [RecordGroup] = []
        var i = 0
        while i < ordered.count {
            if i + 1 < ordered.count, canPair(ordered[i], ordered[i + 1]) {
                out.append(RecordGroup(id: ordered[i].id, first: ordered[i], second: ordered[i + 1]))
                i += 2
            } else {
                out.append(RecordGroup(id: ordered[i].id, first: ordered[i], second: nil))
                i += 1
            }
        }
        return Array(out.reversed())
    }

    /// 判断配对里哪条是奇数页文件
    private func oddEven(_ g: RecordGroup) -> (odd: CWRecord, even: CWRecord)? {
        guard let s = g.second else { return nil }
        if g.first.filename.hasSuffix(".d2") { return (s, g.first) }
        if g.first.filename.hasSuffix(".d1") { return (g.first, s) }
        return g.first.pages >= s.pages ? (g.first, s) : (s, g.first)
    }

    private func load() {
        let conf = cfg()
        guard conf.isValid else {
            message = "请先在设置里填写 1180 地址"
            return
        }
        loading = true
        message = ""
        Task { @MainActor in
            do {
                records = try await APIClient.records(conf)
            } catch {
                message = error.localizedDescription
            }
            loading = false
        }
    }

    /// 预览关闭后再打开打印页，避免 cover 复用到上一次的空内容
    private func openPendingPrintIfNeeded() {
        guard let url = pendingPrintURL else { return }
        pendingPrintURL = nil
        printRequest = PrintRequest(urls: [url])
    }

    private func preview(_ g: RecordGroup) {
        let conf = cfg()
        guard conf.isValid else {
            message = "请先在设置里填写 1180 地址"
            return
        }
        message = ""
        busyId = g.id
        Task { @MainActor in
            do {
                if let pair = oddEven(g) {
                    // 两条记录分别只有奇/偶页，先还原成完整文档再预览、重打
                    let oddURL = try await APIClient.recordFileURL(conf, id: pair.odd.id)
                    let evenURL = try await APIClient.recordFileURL(conf, id: pair.even.id)
                    let merged = FileManager.default.temporaryDirectory
                        .appendingPathComponent("restore_\(UUID().uuidString).pdf")
                    try PageTools.mergeDuplexPair(odd: oddURL, even: evenURL, to: merged)
                    busyId = nil
                    sheet = RecordSheet(id: g.id, url: merged, name: displayName(g.first))
                } else {
                    let url = try await APIClient.recordFileURL(conf, id: g.first.id)
                    busyId = nil
                    sheet = RecordSheet(id: g.id, url: url, name: displayName(g.first))
                }
            } catch {
                busyId = nil
                message = error.localizedDescription
            }
        }
    }
}
