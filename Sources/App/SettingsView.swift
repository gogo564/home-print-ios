import SwiftUI

struct SettingsView: View {
    @AppStorage("server") private var server = ""
    @AppStorage("username") private var username = "admin"
    @AppStorage("password") private var password = ""
    @AppStorage("printerURI") private var printerURI = "http://localhost:631/printers/M1213nf"

    @State private var testing = false
    @State private var testMessage = ""
    @State private var testOK = false
    @State private var printers: [CWPrinter] = []

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("1180 服务")) {
                    TextField("地址，如 192.168.1.85:1180", text: $server)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    TextField("用户名", text: $username)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    SecureField("密码", text: $password)
                    Text("外网使用可填 gogo564.x3322.net:1180，需路由器转发")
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
                    .disabled(testing || server.isEmpty || password.isEmpty)
                    if !testMessage.isEmpty {
                        Text(testMessage)
                            .font(.footnote)
                            .foregroundColor(testOK ? .green : .red)
                    }
                }

                Section(header: Text("说明")) {
                    Text("· 分享：微信里打开文件 → 右上角「…」→ 用其他应用打开 → 家悦打印")
                    Text("· 全部页 / 奇数页 / 偶数页 / 倒序、单双面、份数、纸张均调用 1180 网页端同一套参数")
                    Text("· 这台打印机不支持自动双面时，双面选项会按长边翻页排版，仍需手动翻纸")
                }
                .font(.footnote)
            }
            .navigationTitle("设置")
        }
    }

    private func test() {
        testing = true
        testMessage = ""
        let cfg = ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
        Task { @MainActor in
            do {
                try await APIClient.ensureLogin(cfg)
                let list = try await APIClient.printers(cfg)
                printers = list
                if let first = list.first, printerURI.isEmpty {
                    printerURI = first.uri
                }
                if list.contains(where: { $0.uri == printerURI }) || list.isEmpty {
                    testOK = true
                    testMessage = "登录成功，发现 \(list.count) 台打印机"
                } else {
                    testOK = true
                    testMessage = "登录成功，发现 \(list.count) 台打印机（请选择打印机）"
                }
            } catch {
                testOK = false
                testMessage = error.localizedDescription
            }
            testing = false
        }
    }
}
