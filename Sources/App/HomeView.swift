import SwiftUI

struct HomeView: View {
    @AppStorage("server", store: SharedDefaults.store) private var server = ""
    @AppStorage("username", store: SharedDefaults.store) private var username = "admin"
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = "http://localhost:631/printers/M1213nf"

    @State private var info: PrinterInfo?
    @State private var showSettings = false

    private var cfg: ServerConfig {
        ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
    }

    private var printerName: String {
        printerURI.split(separator: "/").last.map(String.init) ?? "打印机"
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(stateColor)
                            .frame(width: 8, height: 8)
                        Text(stateText)
                        Spacer()
                        Text("队列 \(info?.queuedJobs ?? 0)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                } header: {
                    HStack {
                        Text(printerName)
                        Spacer()
                        Button("刷新") { loadInfo() }.font(.caption)
                    }
                }

                Section(header: Text("打印")) {
                    NavigationLink(destination: PrintView(startMode: "standard", isRoot: false, showModePicker: false)) {
                        Label("文件打印", systemImage: "doc.text")
                    }
                    NavigationLink(destination: PrintView(startMode: "invoice", isRoot: false, showModePicker: false)) {
                        Label("发票合并", systemImage: "doc.on.doc")
                    }
                }

                Section(header: Text("工具")) {
                    NavigationLink(destination: CertView()) {
                        Label("证件照打印", systemImage: "person.text.rectangle")
                    }
                    NavigationLink(destination: A3SplitView()) {
                        Label("A3 分割 A4", systemImage: "scissors")
                    }
                }
            }
            .navigationTitle("云打印")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .onAppear {
                guard cfg.isValid, !password.isEmpty else { return }
                Task { @MainActor in
                    try? await APIClient.ensureLogin(cfg)
                    loadInfo()
                }
            }
        }
    }

    private var stateText: String {
        guard let info = info else {
            return password.isEmpty ? "请先在设置里填写服务器" : "正在获取状态…"
        }
        switch info.state ?? "" {
        case "idle": return "\(printerName) · 就绪"
        case "processing": return "\(printerName) · 打印中"
        case "stopped": return "\(printerName) · 已停止"
        default: return "\(printerName) · \(info.state ?? "未知")"
        }
    }

    private var stateColor: Color {
        guard let info = info else { return .gray }
        switch info.state ?? "" {
        case "idle": return .green
        case "processing": return .blue
        case "stopped": return .red
        default: return .gray
        }
    }

    private func loadInfo() {
        guard cfg.isValid, !password.isEmpty else { return }
        Task { @MainActor in
            info = try? await APIClient.printerInfo(cfg, uri: printerURI)
        }
    }
}
