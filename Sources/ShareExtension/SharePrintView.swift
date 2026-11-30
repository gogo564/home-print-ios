import SwiftUI

struct SharePrintView: View {
    let fileURL: URL
    var onClose: () -> Void

    @AppStorage("server", store: SharedDefaults.store) private var server = "192.168.1.85:1180"
    @AppStorage("username", store: SharedDefaults.store) private var username = "admin"
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = "http://localhost:631/printers/M1213nf"

    @State private var options = PrintOptions()
    @State private var busy = false
    @State private var message = ""
    @State private var isError = false
    @State private var progressText = ""
    @State private var duplexAwaiting = false
    @State private var duplexData: Data?
    @State private var duplexName = ""
    @State private var showCreds = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("文件")) {
                    Text(fileURL.lastPathComponent)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }

                Section {
                    DisclosureGroup(isExpanded: $showCreds) {
                        TextField("地址，如 192.168.1.85:1180", text: $server)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        TextField("用户名", text: $username)
                            .autocapitalization(.none)
                            .disableAutocorrection(true)
                        SecureField("密码", text: $password)
                    } label: {
                        HStack {
                            Text("登录信息")
                            Spacer()
                            Text("\(server) · \(username)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                } header: {
                    Text("1180 服务")
                } footer: {
                    Text("与主 App 共用账号（App Group）；如未生效，请先打开一次主 App。")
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

                    if !duplexAwaiting {
                        Button("手动双面（奇数倒序 + 偶数正序）") {
                            startDuplex()
                        }
                        .disabled(busy || server.isEmpty || password.isEmpty)
                    } else {
                        Button {
                            continueDuplex()
                        } label: {
                            HStack {
                                Spacer()
                                Text("已翻面，继续打印偶数页").bold()
                                Spacer()
                            }
                        }
                        .disabled(busy)
                        Button("取消剩余部分") {
                            duplexAwaiting = false
                            duplexData = nil
                            message = "已取消，未打印偶数页"
                            isError = false
                        }
                        .disabled(busy)
                    }

                    if !progressText.isEmpty {
                        Text(progressText)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }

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
            .onAppear {
                if server.isEmpty || password.isEmpty {
                    showCreds = true
                }
            }
        }
    }

    private func startDuplex() {
        message = ""
        isError = false
        busy = true
        let cfg = ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
        let opts = options
        let file = fileURL
        Task { @MainActor in
            do {
                progressText = "正在准备文档…"
                let (pdf, name) = try await APIClient.preparePDF(cfg, fileURL: file, options: opts)
                let odd = try PageTools.oddReversedPDF(pdf)
                progressText = "正在打印奇数页（倒序）…"
                var oddOptions = opts
                oddOptions.pageSet = "all"
                _ = try await APIClient.printPDF(cfg, data: odd, filename: name, options: oddOptions)
                duplexData = pdf
                duplexName = name
                duplexAwaiting = true
                progressText = ""
                message = "第一趟已提交（奇数页倒序）。翻面放好纸后点「已翻面，继续打印偶数页」。"
                isError = false
            } catch {
                progressText = ""
                message = error.localizedDescription
                isError = true
            }
            busy = false
        }
    }

    private func continueDuplex() {
        guard let pdf = duplexData else { return }
        let name = duplexName.isEmpty ? "duplex.pdf" : duplexName
        message = ""
        isError = false
        busy = true
        let cfg = ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
        let opts = options
        Task { @MainActor in
            do {
                progressText = "正在打印偶数页（正序）…"
                var evenOptions = opts
                evenOptions.pageSet = "even"
                _ = try await APIClient.printPDF(cfg, data: pdf, filename: name, options: evenOptions)
                duplexAwaiting = false
                duplexData = nil
                progressText = ""
                message = "第二趟已提交：偶数页正序。"
                isError = false
            } catch {
                progressText = ""
                message = error.localizedDescription
                isError = true
            }
            busy = false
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
                let raw = error.localizedDescription
                if raw.lowercased().contains("credential") {
                    message = "用户名或密码错误，请展开「登录信息」修改后重试"
                    showCreds = true
                } else {
                    message = raw
                }
                isError = true
            }
            busy = false
        }
    }
}
