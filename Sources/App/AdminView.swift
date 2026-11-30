import SwiftUI

struct AdminView: View {
    @AppStorage("server", store: SharedDefaults.store) private var server = ""
    @AppStorage("username", store: SharedDefaults.store) private var username = "admin"
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = "http://localhost:631/printers/M1213nf"

    @State private var retentionDays = 0
    @State private var users: [AdminUser] = []
    @State private var message = ""
    @State private var isError = false
    @State private var saved = false

    private var cfg: ServerConfig {
        ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
    }

    var body: some View {
        Form {
            Section(header: Text("打印记录保留"),
                     footer: Text("0 表示永久保留。修改后由服务端按天清理。")) {
                Stepper(value: $retentionDays, in: 0...365) {
                    Text(retentionDays == 0 ? "永久保留" : "保留 \(retentionDays) 天")
                }
                Button(action: saveSettings) {
                    HStack {
                        Spacer()
                        Text("保存设置")
                        Spacer()
                    }
                }
                if saved {
                    Text("已保存").font(.footnote).foregroundColor(.green)
                }
                if !message.isEmpty {
                    Text(message).font(.footnote).foregroundColor(isError ? .red : .green)
                }
            }

            Section(header: Text("用户")) {
                if users.isEmpty {
                    Text("读取中…").foregroundColor(.secondary)
                } else {
                    ForEach(users) { u in
                        HStack {
                            Text(u.username)
                            Spacer()
                            Text(u.role == "admin" ? "管理员" : "普通用户")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("管理")
        .onAppear(perform: load)
    }

    private func load() {
        guard cfg.isValid else { return }
        Task { @MainActor in
            do {
                let s = try await APIClient.adminSettings(cfg)
                retentionDays = s.retentionDays
                users = try await APIClient.adminUsers(cfg)
            } catch {
                message = error.localizedDescription
                isError = true
            }
        }
    }

    private func saveSettings() {
        saved = false
        message = ""
        Task { @MainActor in
            do {
                try await APIClient.updateAdminSettings(cfg, retentionDays: retentionDays)
                saved = true
                isError = false
            } catch {
                message = error.localizedDescription
                isError = true
            }
        }
    }
}
