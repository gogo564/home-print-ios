import SwiftUI
import UniformTypeIdentifiers

struct PrintView: View {
    @AppStorage("server") private var server = ""
    @AppStorage("username") private var username = "admin"
    @AppStorage("password") private var password = ""
    @AppStorage("printerURI") private var printerURI = "http://localhost:631/printers/M1213nf"

    struct SelectedFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    @State private var files: [SelectedFile] = []
    @State private var options = PrintOptions()
    @State private var showPicker = false
    @State private var info: PrinterInfo?
    @State private var busy = false
    @State private var progressText = ""
    @State private var message = ""
    @State private var isError = false

    private var allowedTypes: [UTType] {
        var types: [UTType] = [.pdf, .image, .plainText]
        for ext in ["doc", "docx", "xls", "xlsx", "ppt", "pptx"] {
            if let t = UTType(filenameExtension: ext) { types.append(t) }
        }
        return types
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("文件")) {
                    Button(action: { showPicker = true }) {
                        HStack {
                            Image(systemName: "doc.badge.plus")
                            Text("添加文件（PDF / 图片 / Office）")
                            Spacer()
                            Text("\(files.count) 个").foregroundColor(.secondary)
                        }
                    }
                    ForEach(files) { f in
                        HStack {
                            Image(systemName: "doc")
                            Text(f.url.lastPathComponent)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(sizeText(f.url))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .onDelete { files.remove(atOffsets: $0) }
                }

                Section {
                    if password.isEmpty {
                        Text("请先在「设置」里填写 1180 地址和登录密码")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    } else if let info = info {
                        HStack(spacing: 8) {
                            Circle()
                                .fill(stateColor(info))
                                .frame(width: 8, height: 8)
                            Text(stateText(info))
                            Spacer()
                            Text("队列 \(info.queuedJobs ?? 0)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    } else {
                        Text("正在获取打印机状态…")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                } header: {
                    HStack {
                        Text("打印机 \(printerName)")
                        Spacer()
                        Button("刷新") { loadInfo() }
                            .font(.caption)
                    }
                }

                OptionsEditor(options: $options)

                Section {
                    Button(action: printAll) {
                        HStack {
                            Spacer()
                            Text(busy ? "正在提交…" : "开始打印").bold()
                            Spacer()
                        }
                    }
                    .disabled(busy || files.isEmpty || server.isEmpty || password.isEmpty)

                    if !progressText.isEmpty {
                        Text(progressText).font(.footnote).foregroundColor(.secondary)
                    }
                    if !message.isEmpty {
                        Text(message)
                            .font(.footnote)
                            .foregroundColor(isError ? .red : .green)
                    }
                }
            }
            .navigationTitle("云打印")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空") { files.removeAll(); message = "" }
                        .disabled(files.isEmpty || busy)
                }
            }
            .fileImporter(
                isPresented: $showPicker,
                allowedContentTypes: allowedTypes,
                allowsMultipleSelection: true
            ) { result in
                handleImport(result)
            }
            .onAppear { loadInfo() }
        }
    }

    private var printerName: String {
        let parts = printerURI.split(separator: "/")
        return parts.last.map(String.init) ?? "打印机"
    }

    private func sizeText(_ url: URL) -> String {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        if size >= 1048576 { return String(format: "%.1f MB", Double(size) / 1048576.0) }
        if size >= 1024 { return "\(size / 1024) KB" }
        return "\(size) B"
    }

    private func stateText(_ info: PrinterInfo) -> String {
        switch info.state ?? "" {
        case "idle": return "就绪"
        case "processing": return "打印中"
        case "stopped": return "已停止"
        default: return info.state ?? "未知状态"
        }
    }

    private func stateColor(_ info: PrinterInfo) -> Color {
        switch info.state ?? "" {
        case "idle": return .green
        case "processing": return .blue
        case "stopped": return .red
        default: return .gray
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            for url in urls {
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                let dest = FileManager.default.temporaryDirectory
                    .appendingPathComponent("pick_\(UUID().uuidString.prefix(8))_\(url.lastPathComponent)")
                try? FileManager.default.removeItem(at: dest)
                if (try? FileManager.default.copyItem(at: url, to: dest)) != nil {
                    files.append(SelectedFile(url: dest))
                }
            }
            message = ""
            isError = false
        case .failure:
            message = "选择文件失败"
            isError = true
        }
    }

    private func loadInfo() {
        let cfg = ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
        guard cfg.isValid, !password.isEmpty else { return }
        Task { @MainActor in
            info = try? await APIClient.printerInfo(cfg, uri: printerURI)
        }
    }

    private func printAll() {
        guard !files.isEmpty else { return }
        busy = true
        message = ""
        isError = false
        let cfg = ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
        let opts = options
        let list = files
        Task { @MainActor in
            var pages = 0
            var done = 0
            var firstError: String?
            for (i, f) in list.enumerated() {
                progressText = "正在打印 \(i + 1)/\(list.count)：\(f.url.lastPathComponent)"
                do {
                    let r = try await APIClient.print(cfg, fileURL: f.url, options: opts)
                    done += 1
                    pages += (r.pages ?? 0)
                } catch {
                    if firstError == nil { firstError = error.localizedDescription }
                }
            }
            progressText = ""
            if let e = firstError {
                message = "\(done)/\(list.count) 成功，错误：\(e)"
                isError = true
            } else {
                message = "全部提交完成，共 \(pages) 页"
                isError = false
            }
            busy = false
            loadInfo()
        }
    }
}
