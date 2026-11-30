import SwiftUI

struct SettingsView: View {
    @AppStorage("server") private var server = ""
    @AppStorage("token") private var token = ""
    @AppStorage("printer") private var printer = "M1213nf"

    @State private var testing = false
    @State private var testMessage = ""
    @State private var testOK = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("服务器")) {
                    TextField("地址，如 192.168.1.85:8090", text: $server)
                        .keyboardType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    TextField("访问令牌", text: $token)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Text("外网使用时可填 gogo564.x3322.net:8090，需路由器转发")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                Section(header: Text("打印机")) {
                    TextField("队列名", text: $printer)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }

                Section {
                    Button(action: test) {
                        HStack {
                            Spacer()
                            Text(testing ? "测试中…" : "测试连接")
                            Spacer()
                        }
                    }
                    .disabled(testing || server.isEmpty || token.isEmpty)
                    if !testMessage.isEmpty {
                        Text(testMessage)
                            .font(.footnote)
                            .foregroundColor(testOK ? .green : .red)
                    }
                }

                Section(header: Text("说明")) {
                    Text("· 分享：在微信里打开文件 → 右上角「…」→ 用其他应用打开 → 家悦打印")
                    Text("· 这台打印机不支持自动双面：先打「奇数页 + 倒序」，翻面后再打「偶数页 + 正序」")
                    Text("· 单个文件上限由服务器配置（默认 200MB）")
                }
                .font(.footnote)
            }
            .navigationTitle("设置")
        }
    }

    private func test() {
        testing = true
        testMessage = ""
        let cfg = ServerConfig(baseURL: server, token: token, printer: printer)
        Task { @MainActor in
            do {
                let r = try await APIClient.me(cfg: cfg)
                if r.success && r.auth {
                    testOK = true
                    testMessage = "连接成功" + (r.max_mb.map { "，单文件上限 \($0)MB" } ?? "")
                } else {
                    testOK = false
                    testMessage = r.message ?? "令牌无效"
                }
            } catch {
                testOK = false
                testMessage = error.localizedDescription
            }
            testing = false
        }
    }
}
