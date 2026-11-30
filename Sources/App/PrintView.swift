import SwiftUI
import UniformTypeIdentifiers
import PDFKit

struct PrintView: View {
    @EnvironmentObject private var inbox: Inbox
    @AppStorage("server", store: SharedDefaults.store) private var server = ""
    @AppStorage("username", store: SharedDefaults.store) private var username = "admin"
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = "http://localhost:631/printers/M1213nf"

    struct SelectedFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    @State private var mode = "standard"
    @State private var files: [SelectedFile] = []
    @State private var frontImage: UIImage?
    @State private var backImage: UIImage?
    @State private var idPaper = "A4"
    @State private var showFrontPicker = false
    @State private var showBackPicker = false
    @State private var previewItem: PreviewItem?

    @State private var options = PrintOptions()
    @State private var showPicker = false
    @State private var info: PrinterInfo?
    @State private var busy = false
    @State private var progressText = ""
    @State private var message = ""
    @State private var isError = false

    @State private var duplexAwaiting = false
    @State private var duplexData: Data?
    @State private var duplexName = ""

    private var cfg: ServerConfig {
        ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
    }

    private var canPrint: Bool {
        if busy || server.isEmpty || password.isEmpty { return false }
        if mode == "id_card" { return frontImage != nil && backImage != nil }
        return !files.isEmpty
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Picker("模式", selection: $mode) {
                        Text("标准打印").tag("standard")
                        Text("发票打印").tag("invoice")
                        Text("身份证打印").tag("id_card")
                    }
                    .pickerStyle(.segmented)
                }

                if mode == "id_card" {
                    idCardSection
                } else {
                    filesSection
                }

                printerSection
                Section {
                    NavigationLink(destination: CertView()) {
                        Label("证件照打印（按真实尺寸）", systemImage: "person.text.rectangle")
                    }
                    NavigationLink(destination: A3SplitView()) {
                        Label("A3 分割 A4 / 自由分割", systemImage: "scissors")
                    }
                }
                OptionsEditor(options: $options)
                actionSection
            }
            .navigationTitle("云打印")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空") {
                        files.removeAll()
                        frontImage = nil
                        backImage = nil
                        message = ""
                    }
                    .disabled(busy)
                }
            }
            .sheet(isPresented: $showPicker) {
                DocumentPicker { urls in
                    appendFiles(urls)
                }
            }
            .sheet(isPresented: $showFrontPicker) {
                PhotoPicker { image in frontImage = image }
            }
            .sheet(isPresented: $showBackPicker) {
                PhotoPicker { image in backImage = image }
            }
            .sheet(item: $previewItem) { item in
                NavigationView {
                    PreviewSheet(item: item)
                        .navigationTitle("预览")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .navigationBarTrailing) {
                                Button("完成") { previewItem = nil }
                            }
                        }
                }
            }
            .onAppear {
                consumeInbox()
                guard cfg.isValid, !password.isEmpty else { return }
                Task { @MainActor in
                    try? await APIClient.ensureLogin(cfg)
                    loadInfo()
                }
            }
            .onChange(of: inbox.pending.count) { _ in
                consumeInbox()
            }
        }
    }

    // MARK: - 文件区

    private var filesSection: some View {
        Section(header: Text(mode == "invoice" ? "发票文件（可多选，自动合并）" : "文件")) {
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
    }

    private var idCardSection: some View {
        Section(header: Text("身份证（正面 + 反面）")) {
            HStack(spacing: 12) {
                idSlot(title: "正面", image: frontImage) { showFrontPicker = true }
                idSlot(title: "反面", image: backImage) { showBackPicker = true }
            }
            Picker("纸张", selection: $idPaper) {
                Text("A4").tag("A4")
                Text("A5").tag("A5")
            }
        }
    }

    private func idSlot(title: String, image: UIImage?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [5]))
                if let image = image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(4)
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: "person.crop.rectangle.badge.plus")
                        Text(title).font(.caption)
                    }
                    .foregroundColor(.secondary)
                }
            }
            .frame(height: 96)
        }
    }

    private var printerSection: some View {
        Section {
            if password.isEmpty {
                Text("请先在「设置」里填写 1180 地址和登录密码")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else if let info = info {
                HStack(spacing: 8) {
                    Circle().fill(stateColor(info)).frame(width: 8, height: 8)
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
                Button("刷新") { loadInfo() }.font(.caption)
            }
        }
    }

    private var actionSection: some View {
        Section {
            Button(action: startPrint) {
                HStack {
                    Spacer()
                    Text(busy ? "正在提交…" : primaryTitle).bold()
                    Spacer()
                }
            }
            .disabled(!canPrint)

            if mode == "standard" && files.count == 1 && !duplexAwaiting {
                Button("手动双面（奇数正序 → 偶数倒序）") {
                    startDuplex()
                }
                .disabled(busy)
            }

            if duplexAwaiting {
                Button {
                    continueDuplex()
                } label: {
                    HStack {
                        Spacer()
                        Text("放好了，继续打印偶数页").bold()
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

            if mode != "standard" || singlePDF != nil {
                Button(mode == "standard" ? "预览" : "仅合并预览") {
                    previewTapped()
                }
                .disabled(!canPrint)
            }

            if !progressText.isEmpty {
                Text(progressText).font(.footnote).foregroundColor(.secondary)
            }
            if !message.isEmpty {
                Text(message).font(.footnote).foregroundColor(isError ? .red : .green)
            }
        }
    }

    private var primaryTitle: String {
        switch mode {
        case "invoice": return "合并并打印"
        case "id_card": return "合并并打印"
        default: return "开始打印"
        }
    }

    private var singlePDF: URL? {
        guard files.count == 1, let f = files.first, f.url.pathExtension.lowercased() == "pdf" else { return nil }
        return f.url
    }

    // MARK: - 逻辑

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

    private var printerName: String {
        printerURI.split(separator: "/").last.map(String.init) ?? "打印机"
    }

    private func appendFiles(_ urls: [URL]) {
        for url in urls {
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("pick_\(UUID().uuidString.prefix(8))_\(url.lastPathComponent)")
            try? FileManager.default.removeItem(at: dest)
            if (try? FileManager.default.copyItem(at: url, to: dest)) != nil {
                files.append(SelectedFile(url: dest))
            }
        }
        message = ""
        isError = false
    }

    private func consumeInbox() {
        let urls = inbox.takeAll()
        if !urls.isEmpty {
            appendFiles(urls)
        }
    }

    private func loadInfo() {
        guard cfg.isValid, !password.isEmpty else { return }
        Task { @MainActor in
            info = try? await APIClient.printerInfo(cfg, uri: printerURI)
        }
    }

    private func startPrint() {
        message = ""
        isError = false
        busy = true
        switch mode {
        case "invoice":
            composeAndDo(printAfter: true)
        case "id_card":
            composeAndDo(printAfter: true)
        default:
            printFiles()
        }
    }

    private func previewTapped() {
        if mode == "standard" {
            if let url = singlePDF {
                previewItem = PreviewItem(url: url)
            }
        } else {
            message = ""
            isError = false
            busy = true
            composeAndDo(printAfter: false)
        }
    }

    private func printFiles() {
        let list = files
        let opts = options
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

    private func startDuplex() {
        guard files.count == 1, let file = files.first else { return }
        message = ""
        isError = false
        busy = true
        let opts = options
        Task { @MainActor in
            do {
                progressText = "正在准备文档…"
                let (pdf, name) = try await APIClient.preparePDF(cfg, fileURL: file.url, options: opts)
                progressText = "正在打印奇数页（正序）…"
                var firstPass = opts
                firstPass.pageSet = "odd"
                _ = try await APIClient.printPDF(cfg, data: pdf, filename: name, options: firstPass)
                duplexData = pdf
                duplexName = name
                duplexAwaiting = true
                progressText = ""
                message = "第一趟已提交：奇数页正序。出纸原样放回进纸盒（空白面朝上，不要翻面），再点「放好了，继续打印偶数页」。"
                isError = false
            } catch {
                progressText = ""
                message = error.localizedDescription
                isError = true
            }
            busy = false
            loadInfo()
        }
    }

    private func continueDuplex() {
        guard let pdf = duplexData else { return }
        let name = duplexName.isEmpty ? "duplex.pdf" : duplexName
        message = ""
        isError = false
        busy = true
        let opts = options
        Task { @MainActor in
            do {
                progressText = "正在打印偶数页（倒序）…"
                var secondPass = opts
                secondPass.pageSet = "even-reverse"
                _ = try await APIClient.printPDF(cfg, data: pdf, filename: name, options: secondPass)
                duplexAwaiting = false
                duplexData = nil
                progressText = ""
                message = "第二趟已提交：偶数页倒序。取纸后顶面就是第 1 页。"
                isError = false
            } catch {
                progressText = ""
                message = error.localizedDescription
                isError = true
            }
            busy = false
            loadInfo()
        }
    }

    private func composeAndDo(printAfter: Bool) {
        let opts = options
        let modeValue = mode
        let paper = idPaper

        if modeValue == "id_card" {
            guard let front = frontImage, let back = backImage,
                  let pdf = IDCardComposer.pdf(front: front, back: back, paper: paper) else {
                busy = false
                message = "请先选择身份证正反面"
                isError = true
                return
            }
            var idOptions = opts
            idOptions.paperSize = paper
            Task { @MainActor in
                if printAfter {
                    progressText = "正在提交打印…"
                    do {
                        let r = try await APIClient.printPDF(cfg, data: pdf, filename: "身份证.pdf", options: idOptions)
                        var text = "已提交"
                        if let job = r.jobId, !job.isEmpty { text += "：\(job)" }
                        message = text
                        isError = false
                    } catch {
                        message = error.localizedDescription
                        isError = true
                    }
                    progressText = ""
                    loadInfo()
                } else {
                    previewItem = PreviewItem(data: pdf)
                }
                busy = false
            }
            return
        }

        let uploads: [APIClient.UploadFile] = files.compactMap { f in
            guard let data = try? Data(contentsOf: f.url) else { return nil }
            return APIClient.UploadFile(name: f.url.lastPathComponent,
                                        mime: APIClient.mimeType(for: f.url.pathExtension),
                                        data: data)
        }

        Task { @MainActor in
            do {
                progressText = "正在合并…"
                let pdf = try await APIClient.compose(cfg, mode: modeValue, paper: nil, files: uploads)
                progressText = ""
                if printAfter {
                    progressText = "正在提交打印…"
                    let r = try await APIClient.printPDF(cfg, data: pdf, filename: "发票合并.pdf", options: opts)
                    var text = "已提交"
                    if let job = r.jobId, !job.isEmpty { text += "：\(job)" }
                    if let pages = r.pages { text += "，共 \(pages) 页" }
                    message = text
                    isError = false
                } else {
                    previewItem = PreviewItem(data: pdf)
                }
                progressText = ""
            } catch {
                progressText = ""
                message = error.localizedDescription
                isError = true
            }
            busy = false
            if printAfter { loadInfo() }
        }
    }
}
