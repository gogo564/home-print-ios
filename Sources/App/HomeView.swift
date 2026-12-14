import SwiftUI

struct HomeView: View {
    @AppStorage("server", store: SharedDefaults.store) private var server = ""
    @AppStorage("lanServer", store: SharedDefaults.store) private var lanServer = ""
    @AppStorage("activeZone", store: SharedDefaults.store) private var activeZone = "wan"
    @AppStorage("username", store: SharedDefaults.store) private var username = "admin"
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = "http://localhost:631/printers/M1213nf"

    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var inbox: Inbox
    @State private var info: PrinterInfo?
    @State private var showIncomingPrint = false
    @State private var showQueue = false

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
                        if !lanServer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(activeZone == "lan" ? "内网" : "外网")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color(.secondarySystemFill)))
                        }
                        Button {
                            showQueue = true
                        } label: {
                            HStack(spacing: 2) {
                                Text("队列 \(info?.queuedJobs ?? 0)")
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .font(.caption)
                            .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                        .contentShape(Rectangle())
                        .tapTarget()
                    }
                } header: {
                    HStack {
                        Text(printerName)
                        Spacer()
                        Button {
                            loadInfo()
                        } label: {
                            Label("刷新", systemImage: "arrow.clockwise")
                                .font(.subheadline)
                        }
                        .buttonStyle(.borderless)
                        .tapTarget()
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
            .background(
                NavigationLink(
                    destination: PrintView(startMode: "standard", isRoot: false, showModePicker: false),
                    isActive: $showIncomingPrint
                ) {
                    EmptyView()
                }
                .hidden()
            )
            .onAppear {
                refreshConnection()
                openIncomingIfNeeded()
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active {
                    refreshConnection()
                    openIncomingIfNeeded()
                }
            }
            .onChange(of: inbox.pending.count) { _ in
                openIncomingIfNeeded()
            }
            .sheet(isPresented: $showQueue, onDismiss: { loadInfo() }) {
                QueueJobsView()
            }
        }
    }

    /// 从微信「用其他应用打开」进来时，直接进入文件打印页（PrintView 会自行接收文件）
    private func openIncomingIfNeeded() {
        guard !inbox.pending.isEmpty, !showIncomingPrint else { return }
        showIncomingPrint = true
    }

    /// 先解析内网 / 外网，再登录并取状态
    private func refreshConnection() {
        guard !password.isEmpty else { return }
        Task { @MainActor in
            let base = await EndpointResolver.resolve()
            guard !base.isEmpty else { return }
            let c = ServerConfig(baseURL: base, username: username, password: password, printerURI: printerURI)
            try? await APIClient.ensureLogin(c)
            info = try? await APIClient.printerInfo(c, uri: printerURI)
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
