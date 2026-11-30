import SwiftUI
import UniformTypeIdentifiers

struct PrintView: View {
    @AppStorage("server") private var server = ""
    @AppStorage("username") private var username = "admin"
    @AppStorage("password") private var password = ""
    @AppStorage("printerURI") private var printerURI = "http://localhost:631/printers/M1213nf"

    @State private var options = PrintOptions()
    @State private var showPicker = false
    @State private var pickedURL: URL?
    @State private var busy = false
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
                            Text(pickedURL?.lastPathComponent ?? "选择文件（PDF / 图片 / Office）")
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                        }
                    }
                }

                OptionsEditor(options: $options)

                Section {
                    Button(action: submit) {
                        HStack {
                            Spacer()
                            Text(busy ? "正在提交…" : "开始打印").bold()
                            Spacer()
                        }
                    }
                    .disabled(busy || pickedURL == nil || server.isEmpty || password.isEmpty)

                    if server.isEmpty || password.isEmpty {
                        Text("请先在「设置」里填写 1180 地址、用户名和密码")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    if !message.isEmpty {
                        Text(message)
                            .font(.footnote)
                            .foregroundColor(isError ? .red : .green)
                    }
                }
            }
            .navigationTitle("家悦打印")
            .fileImporter(
                isPresented: $showPicker,
                allowedContentTypes: allowedTypes,
                allowsMultipleSelection: false
            ) { result in
                handleImport(result)
            }
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("pick_\(UUID().uuidString.prefix(8))_\(url.lastPathComponent)")
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.copyItem(at: url, to: dest)
                pickedURL = dest
                message = ""
                isError = false
            } catch {
                message = "读取文件失败"
                isError = true
            }
        case .failure:
            message = "选择文件失败"
            isError = true
        }
    }

    private func submit() {
        guard let file = pickedURL else { return }
        busy = true
        message = ""
        isError = false
        let cfg = ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
        let opts = options
        Task { @MainActor in
            do {
                let r = try await APIClient.print(cfg, fileURL: file, options: opts)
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
