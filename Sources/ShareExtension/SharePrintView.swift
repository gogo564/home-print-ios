import SwiftUI

struct SharePrintView: View {
    let fileURL: URL
    var onClose: () -> Void

    @AppStorage("server") private var server = "192.168.1.85:1180"
    @AppStorage("username") private var username = "admin"
    @AppStorage("password") private var password = ""
    @AppStorage("printerURI") private var printerURI = "http://localhost:631/printers/M1213nf"

    @State private var options = PrintOptions()
    @State private var busy = false
    @State private var message = ""
    @State private var isError = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("文件")) {
                    Text(fileURL.lastPathComponent)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }

                if server.isEmpty || password.isEmpty {
                    Section(header: Text("首次使用：填写 1180 登录信息")) {
                        TextField("地址，如 192.168.1.85:1180", text: $server)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        TextField("用户名", text: $username)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        SecureField("密码", text: $password)
                    }
                }

                OptionsEditor(options: $options)

                Section {
                    Button(action: submit) {
                        HStack {
                            Spacer()
                            Text(busy ? "正在提交…" : "立即打印").bold()
                            Spacer()
                        }
                    }
                    .disabled(busy || server.isEmpty || password.isEmpty)

                    if !message.isEmpty {
                        Text(message)
                            .font(.footnote)
                            .foregroundColor(isError ? .red : .green)
                    }
                }

                Section {
                    Button("完成") { onClose() }
                }
            }
            .navigationTitle("云打印")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func submit() {
        busy = true
        message = ""
        isError = false
        let cfg = ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
        let opts = options
        Task { @MainActor in
            do {
                let r = try await APIClient.print(cfg, fileURL: fileURL, options: opts)
                var text = "已提交"
                if let job = r.jobId, !job.isEmpty { text += "：\(job)" }
                if let pages = r.pages { text += "，共 \(pages) 页" }
                message = text
                isError = false
            } catch {
                message = error.localizedDescription
                isError = true
            }
            busy = false
        }
    }
}
