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

    var body: some View {
        NavigationView {
            List {
                Section(header: Text("最近打印")) {
                    if loading && records.isEmpty {
                        Text("读取中…").foregroundColor(.secondary)
                    } else if records.isEmpty {
                        Text("暂无记录").foregroundColor(.secondary)
                    } else {
                        ForEach(records) { r in
                            row(r)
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
    private func row(_ r: CWRecord) -> some View {
        Button {
            preview(r)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.filename).lineLimit(1).foregroundColor(.primary)
                    HStack(spacing: 6) {
                        Text("\(r.pages) 页")
                        Text(r.status)
                        if r.isColor == true { Text("彩色") }
                        if r.isDuplex == true { Text("双面") }
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                    Text(displayTime(r.createdAt))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if busyId == r.id {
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
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: iso) {
            let out = DateFormatter()
            out.dateFormat = "MM-dd HH:mm"
            return out.string(from: d)
        }
        return iso.replacingOccurrences(of: "T", with: " ").replacingOccurrences(of: "Z", with: "")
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

    private func preview(_ r: CWRecord) {
        let conf = cfg()
        guard conf.isValid else {
            message = "请先在设置里填写 1180 地址"
            return
        }
        message = ""
        busyId = r.id
        Task { @MainActor in
            do {
                let url = try await APIClient.recordFileURL(conf, id: r.id)
                busyId = nil
                sheet = RecordSheet(id: r.id, url: url, name: r.filename)
            } catch {
                busyId = nil
                message = error.localizedDescription
            }
        }
    }
}
