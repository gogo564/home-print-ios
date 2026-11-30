import SwiftUI

struct SharePrintView: View {
    let fileURL: URL
    var onClose: () -> Void

    @AppStorage("server") private var server = ""
    @AppStorage("token") private var token = ""
    @AppStorage("printer") private var printer = "M1213nf"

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

                if server.isEmpty || token.isEmpty {
                    Section(header: Text("首次使用：填写服务器")) {
                        TextField("地址，如 192.168.1.85:8090", text: $server)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        TextField("访问令牌", text: $token)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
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
                    .disabled(busy || server.isEmpty || token.isEmpty)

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
            .navigationTitle("家悦打印")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func submit() {
        busy = true
        message = ""
        isError = false
        let cfg = ServerConfig(baseURL: server, token: token, printer: printer)
        let opts = options
        Task { @MainActor in
            do {
                let r = try await APIClient.print(cfg: cfg, fileURL: fileURL, options: opts)
                var text = "已提交 \(r.job ?? "")"
                if let kept = r.kept, !kept.isEmpty {
                    text += "，实际页 \(kept.map(String.init).joined(separator: ","))"
                }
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
