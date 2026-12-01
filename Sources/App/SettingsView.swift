import SwiftUI

struct SettingsView: View {
    @AppStorage("server", store: SharedDefaults.store) private var server = ""
    @AppStorage("lanServer", store: SharedDefaults.store) private var lanServer = ""
    @AppStorage("wanServer", store: SharedDefaults.store) private var wanServer = ""
    @AppStorage("activeZone", store: SharedDefaults.store) private var activeZone = "wan"
    @AppStorage("autoSwitch", store: SharedDefaults.store) private var autoSwitch = true
    @AppStorage("username", store: SharedDefaults.store) private var username = "admin"
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = "http://localhost:631/printers/M1213nf"

    @State private var testing = false
    @State private var detecting = false
    @State private var detectMessage = ""
    @State private var testMessage = ""
    @State private var testOK = false
    @State private var printers: [CWPrinter] = []
    @State private var version = ""

    private var zoneText: String {
        if server.isEmpty { return "未配置" }
        return activeZone == "lan" ? "内网 · \(server)" : "外网 · \(server)"
    }

    private var hasAddress: Bool {
        !lanServer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !wanServer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !server.isEmpty
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("1180 服务"),
                        footer: Text("在家自动走内网，外出自动走外网；只填一个也可以。")) {
                    TextField("内网地址，如 192.168.1.85:1180", text: $lanServer)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    TextField("外网地址，如 gogo564.x3322.net:1180", text: $wanServer)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Toggle("自动切换（在家优先内网）", isOn: $autoSwitch)
                    HStack {
                        Text("当前使用")
                        Spacer()
                        Text(zoneText)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    Button {
                        detect()
                    } label: {
                        HStack {
                            Text(detecting ? "检测中…" : "立即检测并切换")
                            Spacer()
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                    .disabled(detecting)
                    if !detectMessage.isEmpty {
                        Text(detectMessage)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    TextField("用户名", text: $username)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    SecureField("密码", text: $password)
                    Text(SharedDefaults.isGroupAvailable
                         ? "账号已与分享扩展共用（App Group），首次安装后打开一次本 App 即可。"
                         : "当前未启用 App Group，分享扩展需单独填写账号。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                Section(header: Text("打印机")) {
                    if printers.isEmpty {
                        TextField("打印机 URI", text: $printerURI)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                    } else {
                        Picker("打印机", selection: $printerURI) {
                            ForEach(printers) { p in
                                Text(p.name).tag(p.uri)
                            }
                        }
                    }
                }

                Section {
                    Button(action: test) {
                        HStack {
                            Spacer()
                            Text(testing ? "测试中…" : "测试连接")
                            Spacer()
                        }
                    }
                    .disabled(testing || !hasAddress || password.isEmpty)
                    if !testMessage.isEmpty {
                        Text(testMessage)
                            .font(.footnote)
                            .foregroundColor(testOK ? .green : .red)
                    }
                }

                Section(header: Text("系统")) {
                    NavigationLink(destination: AdminView()) {
                        Label("管理（记录保留 / 用户）", systemImage: "gearshape.2")
                    }
                    HStack {
                        Text("服务端版本")
                        Spacer()
                        Text(version.isEmpty ? "—" : version)
                            .foregroundColor(.secondary)
                    }
                }

                Section(header: Text("说明")) {
                    Text("· 分享：微信里打开文件 → 右上角「…」→ 用其他应用打开 → 云打印")
                    Text("· 参数与 1180 网页端一致：份数、彩色、单双面、奇偶页与倒序、页码范围、纸张、方向、缩放、镜像")
                    Text("· 可一次添加多个文件批量打印")
                }
                .font(.footnote)
            }
            .navigationTitle("设置")
            .onAppear { loadVersion() }
        }
    }

    private func loadVersion() {
        let cfg = ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
        guard cfg.isValid else { return }
        Task { @MainActor in
            version = (try? await APIClient.version(cfg)) ?? ""
        }
    }

    private func detect() {
        detecting = true
        detectMessage = "正在检测…"
        Task { @MainActor in
            let base = await EndpointResolver.resolve(force: true)
            if base.isEmpty {
                detectMessage = "请先填写内网或外网地址"
            } else {
                let zone = EndpointResolver.activeZone == "lan" ? "内网" : "外网"
                detectMessage = "当前使用\(zone)：\(base)"
            }
            detecting = false
        }
    }

    private func test() {
        testing = true
        testMessage = ""
        Task { @MainActor in
            let base = await EndpointResolver.resolve(force: true)
            let cfg = ServerConfig(baseURL: base, username: username, password: password, printerURI: printerURI)
            do {
                try await APIClient.ensureLogin(cfg)
                let list = try await APIClient.printers(cfg)
                printers = list
                if !list.contains(where: { $0.uri == printerURI }), let first = list.first {
                    printerURI = first.uri
                }
                testOK = true
                testMessage = "登录成功，发现 \(list.count) 台打印机"
                version = (try? await APIClient.version(cfg)) ?? ""
            } catch {
                testOK = false
                testMessage = error.localizedDescription
            }
            testing = false
        }
    }
}
