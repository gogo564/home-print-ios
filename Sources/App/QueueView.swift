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
            .sheet(item: $sheet) { item in
                NavigationView {
                    FilePreviewScreen(url: item.url)
                        .navigationTitle(item.name)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("完成") { sheet = nil }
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
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button {
                reprint(r)
            } label: {
                Label("重打", systemImage: "printer.fill")
            }
            .tint(.indigo)

            Button {
                preview(r)
            } label: {
                Label("预览", systemImage: "eye")
            }
            .tint(.blue)
        }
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

    private func reprint(_ r: CWRecord) {
        let conf = cfg()
        guard conf.isValid else {
            message = "请先在设置里填写 1180 地址"
            return
        }
        message = ""
        busyId = r.id
        var options = PrintOptions()
        options.color = r.isColor ?? false
        options.duplex = (r.isDuplex ?? false) ? "two-sided-long-edge" : "one-sided"
        Task { @MainActor in
            do {
                let url = try await APIClient.recordFileURL(conf, id: r.id)
                let result = try await APIClient.print(conf, fileURL: url, options: options)
                try? FileManager.default.removeItem(at: url)
                busyId = nil
                let pages = result.pages.map { "，\($0) 页" } ?? ""
                message = "已提交重打：\(r.filename)\(pages)"
            } catch {
                busyId = nil
                message = "重打失败：\(error.localizedDescription)"
            }
        }
    }
}
