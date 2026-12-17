import SwiftUI

struct SharePrintView: View {
    let fileURL: URL
    var onClose: () -> Void

    @AppStorage("server", store: SharedDefaults.store) private var server = "192.168.1.85:1180"
    @AppStorage("lanServer", store: SharedDefaults.store) private var lanServer = ""
    @AppStorage("wanServer", store: SharedDefaults.store) private var wanServer = ""
    @AppStorage("activeZone", store: SharedDefaults.store) private var activeZone = "wan"
    @AppStorage("username", store: SharedDefaults.store) private var username = "admin"
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = "http://localhost:631/printers/M1213nf"

    @State private var options = PrintOptions()
    @State private var busy = false
    @State private var message = ""
    @State private var isError = false
    @State private var progressText = ""
    @State private var duplexAwaiting = false
    @State private var duplexFile: URL?
    @State private var duplexName = ""
    @State private var showCreds = false
    @State private var showAdvanced = false
    @State private var stagedText = ""

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("文件")) {
                    NavigationLink(destination: FilePreviewScreen(url: fileURL,
                                                                  orientation: options.orientation,
                                                                  paper: options.paperSize)) {
                        HStack(spacing: 12) {
                            FileThumbnailView(url: fileURL, size: 56)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(fileURL.lastPathComponent)
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                                    .foregroundColor(.primary)
                                Text(subtitleText)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section {
                    DisclosureGroup(isExpanded: $showCreds) {
                        if hasAddressConfigured {
                            HStack {
                                Text("当前地址")
                                Spacer()
                                Text("\(activeZone == "lan" ? "内网" : "外网") · \(server)")
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        } else {
                            TextField("地址，如 192.168.1.85:1180", text: $wanServer)
                                .keyboardType(.URL)
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                        }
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
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                } header: {
                    Text("1180 服务")
                } footer: {
                    Text("地址自动在内网/外网间切换，可在主 App 设置里修改。")
                }

                Section {
                    DisclosureGroup(isExpanded: $showAdvanced) {
                        OptionsEditor(options: $options, embedded: true)
                    } label: {
                        Label("更多设置", systemImage: "slider.horizontal.3")
                    }
                }

                Section {
                    Button(action: submit) {
                        HStack {
                            Spacer()
                            Text(busy ? "正在提交…" : "立即打印").bold()
                            Spacer()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(busy || server.isEmpty || password.isEmpty)

                    if !duplexAwaiting {
                        Button("手动双面（奇数正序 → 偶数倒序）") {
                            startDuplex()
                        }
                        .buttonStyle(SecondaryActionButtonStyle())
                        .disabled(busy || server.isEmpty || password.isEmpty)
                    } else {
                        Button {
                            continueDuplex()
                        } label: {
                            HStack {
                                Spacer()
                                Text("放好了，继续打印偶数页").bold()
                                Spacer()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(busy)
                        Button("取消剩余部分") {
                            duplexAwaiting = false
                            if let f = duplexFile { try? FileManager.default.removeItem(at: f) }
                            duplexFile = nil
                            message = "已取消，未打印偶数页"
                            isError = false
                        }
                        .buttonStyle(SecondaryActionButtonStyle())
                        .disabled(busy)
                    }

                    Button {
                        stageToApp()
                    } label: {
                        HStack {
                            Spacer()
                            Text("在 App 中打印")
                            Spacer()
                        }
                    }
                    .buttonStyle(SecondaryActionButtonStyle())
                    .disabled(busy)

                    if !stagedText.isEmpty {
                        Text(stagedText)
                            .font(.footnote)
                            .foregroundColor(.green)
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
                        .buttonStyle(SecondaryActionButtonStyle())
                }
            }
            .navigationTitle("云打印")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                EndpointResolver.migrateLegacyIfNeeded()
                Task { await EndpointResolver.resolve() }
                if !hasAddressConfigured || password.isEmpty {
                    showCreds = true
                }
            }
        }
    }

    private var hasAddressConfigured: Bool {
        !lanServer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !wanServer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var subtitleText: String {
        let size = FileInfo.sizeText(fileURL)
        return size.isEmpty ? "点击预览" : "\(size) · 点击预览"
    }

    private func stageToApp() {
        message = ""
        isError = false
        if SharedInbox.stage(fileURL) {
            stagedText = "已保存到云打印。关闭本页后打开桌面上的「云打印」，会自动进入打印页。"
        } else {
            stagedText = ""
            message = "当前安装方式不支持共享容器，请在主 App 里直接选择文件"
            isError = true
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
            var prepared: URL?
            var converted = false
            do {
                progressText = "正在准备文档…"
                let (pdfURL, name) = try await APIClient.preparePDFFile(cfg, fileURL: file, options: opts)
                prepared = pdfURL
                converted = pdfURL != file

                progressText = "正在拆分奇偶页…"
                let dir = FileManager.default.temporaryDirectory
                let oddURL = dir.appendingPathComponent("duplex_odd_\(UUID().uuidString).pdf")
                let evenURL = dir.appendingPathComponent("duplex_even_\(UUID().uuidString).pdf")
                try PageTools.extract(pdfURL, to: oddURL, odd: true, descending: false)
                try PageTools.extract(pdfURL, to: evenURL, odd: false, descending: true)

                progressText = "正在打印奇数页（正序）…"
                var firstPass = opts
                firstPass.pageSet = "all"
                _ = try await APIClient.submitPrintFile(cfg, fileURL: oddURL, filename: name + ".d1", options: firstPass)
                try? FileManager.default.removeItem(at: oddURL)

                duplexFile = evenURL
                duplexName = name
                duplexAwaiting = true
                progressText = ""
                message = "第一趟已提交：奇数页正序。出纸原样放回（空白面朝上，不要翻面），再点继续。"
                isError = false
            } catch {
                progressText = ""
                message = error.localizedDescription
                isError = true
            }
            if converted, let prepared { try? FileManager.default.removeItem(at: prepared) }
            busy = false
        }
    }

    private func continueDuplex() {
        guard let evenURL = duplexFile else { return }
        let name = duplexName.isEmpty ? "duplex.pdf" : duplexName
        message = ""
        isError = false
        busy = true
        let cfg = ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
        let opts = options
        Task { @MainActor in
            do {
                progressText = "正在打印偶数页（倒序）…"
                var secondPass = opts
                secondPass.pageSet = "all"
                _ = try await APIClient.submitPrintFile(cfg, fileURL: evenURL, filename: name + ".d2", options: secondPass)
                duplexAwaiting = false
                duplexFile = nil
                try? FileManager.default.removeItem(at: evenURL)
                progressText = ""
                message = "第二趟已提交：偶数页倒序。取纸后顶面就是第 1 页。"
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
