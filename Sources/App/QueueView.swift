import SwiftUI

struct RecordsView: View {
    @AppStorage("server", store: SharedDefaults.store) private var server = ""
    @AppStorage("username", store: SharedDefaults.store) private var username = "admin"
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = "http://localhost:631/printers/M1213nf"

    @State private var records: [CWRecord] = []
    @State private var message = ""
    @State private var loading = false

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
                            VStack(alignment: .leading, spacing: 3) {
                                Text(r.filename).lineLimit(1)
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
                    Button("刷新") { load() }
                }
            }
            .onAppear { load() }
        }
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
        let cfg = ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
        guard cfg.isValid else {
            message = "请先在设置里填写 1180 地址"
            return
        }
        loading = true
        message = ""
        Task { @MainActor in
            do {
                records = try await APIClient.records(cfg)
            } catch {
                message = error.localizedDescription
            }
            loading = false
        }
    }
}
