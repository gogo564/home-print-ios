import SwiftUI
import UIKit
import UniformTypeIdentifiers
import PDFKit

struct PrintView: View {
    @EnvironmentObject private var inbox: Inbox
    @AppStorage("server", store: SharedDefaults.store) private var server = ""
    @AppStorage("username", store: SharedDefaults.store) private var username = "admin"
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = "http://localhost:631/printers/M1213nf"

    private let startMode: String
    private let isRoot: Bool
    private let showModePicker: Bool
    private let initialFiles: [URL]

    init(startMode: String = "standard", isRoot: Bool = true, showModePicker: Bool = true, initialFiles: [URL] = []) {
        self.startMode = startMode
        self.isRoot = isRoot
        self.showModePicker = showModePicker
        self.initialFiles = initialFiles
        _mode = State(initialValue: startMode)
    }

    struct SelectedFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    @State private var mode = "standard"
    @State private var files: [SelectedFile] = []
    @State private var previewItem: PreviewItem?
    @State private var showAdvanced = false

    @State private var options = PrintOptions()
    @State private var showPicker = false
    @State private var showPhotoPicker = false
    @State private var info: PrinterInfo?
    @State private var busy = false
    @State private var progressText = ""
    @State private var message = ""
    @State private var isError = false

    @State private var duplexAwaiting = false
    @State private var duplexFile: URL?
    @State private var duplexName = ""
    @State private var didLoadInitial = false

    private var cfg: ServerConfig {
        ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
    }

    private var canPrint: Bool {
        if busy || server.isEmpty || password.isEmpty { return false }
        return !files.isEmpty
    }

    var body: some View {
        if isRoot {
            NavigationView { content }
        } else {
            content
        }
    }

    private var content: some View {
        Form {
            if showModePicker {
                Section {
                    Picker("模式", selection: $mode) {
                        Text("标准打印").tag("standard")
                        Text("发票打印").tag("invoice")
                    }
                    .pickerStyle(.segmented)
                }
            }

            filesSection

            printerSection

            Section {
                DisclosureGroup(isExpanded: $showAdvanced) {
                    OptionsEditor(options: $options, embedded: true)
                } label: {
                    Label("更多设置", systemImage: "slider.horizontal.3")
                }
            }

            if showModePicker {
                Section {
                    NavigationLink(destination: CertView()) {
                        Label("证件照打印（按真实尺寸）", systemImage: "person.text.rectangle")
                    }
                    NavigationLink(destination: A3SplitView()) {
                        Label("A3 分割 A4 / 自由分割", systemImage: "scissors")
                    }
                }
            }
        }
            .navigationTitle(showModePicker ? "云打印" : (startMode == "invoice" ? "发票合并" : "文件打印"))
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空") {
                        files.removeAll()
                        message = ""
                    }
                    .disabled(busy)
                }
            }
            .safeAreaInset(edge: .bottom) {
                bottomBar
            }
            .sheet(isPresented: $showPicker) {
                DocumentPicker { urls in
                    appendFiles(urls)
                }
            }
            .sheet(isPresented: $showPhotoPicker) {
                MultiPhotoPicker(limit: 10) { images in
                    appendImages(images)
                }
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
                if !didLoadInitial {
                    didLoadInitial = true
                    if !initialFiles.isEmpty { appendFiles(initialFiles) }
                }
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

    // MARK: - 文件区

    private var filesSection: some View {
        Section(header: Text(mode == "invoice" ? "发票文件（可多选，自动合并）" : "文件")) {
            if files.isEmpty {
                Button(action: { showPicker = true }) {
                    VStack(spacing: 8) {
                        Image(systemName: "doc.badge.plus")
                            .font(.system(size: 32, weight: .light))
                        Text("选择文件")
                            .font(.title3.bold())
                        Text("PDF / 图片 / Office，可多选")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .foregroundColor(.accentColor)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(Color.accentColor.opacity(0.35),
                                          style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
                    )
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))
                .listRowBackground(Color.clear)

                Button(action: { showPhotoPicker = true }) {
                    Label("从相册选择照片", systemImage: "photo.on.rectangle.angled")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.accentColor.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 0, leading: 14, bottom: 8, trailing: 14))
                .listRowBackground(Color.clear)
            } else {
                Button(action: { showPicker = true }) {
                    HStack(spacing: 10) {
                        Image(systemName: "doc.badge.plus")
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("继续添加文件").font(.headline)
                            Text("已选 \(files.count) 个文件").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))

                Button(action: { showPhotoPicker = true }) {
                    HStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.title3)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("从相册添加照片").font(.headline)
                            Text("可多选，自动转 PDF 打印").font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 0, leading: 14, bottom: 10, trailing: 14))

                ForEach(files) { f in
                    Button {
                        previewFile(f.url)
                    } label: {
                        HStack {
                            Image(systemName: "doc")
                            Text(f.url.lastPathComponent)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundColor(.primary)
                            Spacer()
                            Image(systemName: "eye")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                            Text(sizeText(f.url))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { files.remove(atOffsets: $0) }
            }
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
                Button {
                    loadInfo()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                        .font(.subheadline)
                }
                .buttonStyle(.borderless)
                .tapTarget()
            }
        }
    }

    /// 常驻底部操作栏：主按钮永远可见，避免主次不清
    private var bottomBar: some View {
        VStack(spacing: 8) {
            if !progressText.isEmpty {
                Text(progressText)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !message.isEmpty {
                Text(message)
                    .font(.caption)
                    .foregroundColor(isError ? .red : .green)
                    .frame(maxWidth: .infinity, alignment: .leading)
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
            } else {
                Button(action: startPrint) {
                    HStack {
                        Spacer()
                        Text(busy ? "正在提交…" : primaryTitle).bold()
                        Spacer()
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canPrint)

                HStack(spacing: 12) {
                    if mode == "standard" && files.count == 1 {
                        Button("手动双面打印") { startDuplex() }
                            .buttonStyle(SecondaryActionButtonStyle())
                            .disabled(busy)
                    }
                    if mode != "standard" {
                        Button("仅合并预览") { previewTapped() }
                            .buttonStyle(SecondaryActionButtonStyle())
                            .disabled(!canPrint)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(Material.bar)
    }

    private var primaryTitle: String {
        switch mode {
        case "invoice": return "合并并打印"
        default: return "开始打印"
        }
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

    /// 相册图片：纠正方向后写成 JPEG 临时文件，再走统一的多文件追加流程
    private func appendImages(_ images: [UIImage]) {
        guard !images.isEmpty else { return }
        var urls: [URL] = []
        for (idx, image) in images.enumerated() {
            let fixed = normalizedImage(image)
            guard let data = fixed.jpegData(compressionQuality: 0.9) else { continue }
            let name = "photo_\(Int(Date().timeIntervalSince1970))_\(idx).jpg"
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            do {
                try data.write(to: url, options: .atomic)
                urls.append(url)
            } catch {
                continue
            }
        }
        if urls.isEmpty {
            message = "相册图片读取失败"
            isError = true
            return
        }
        appendFiles(urls)
    }

    private func normalizedImage(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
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
        default:
            printFiles()
        }
    }

    private func previewTapped() {
        message = ""
        isError = false
        busy = true
        composeAndDo(printAfter: false)
    }

    /// PDF/图片本地预览；Office 等无法本地渲染的文件交给服务端转 PDF，和实际打印效果一致。
    private func previewFile(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            previewItem = PreviewItem(url: url)
            return
        }
        if ["png", "jpg", "jpeg", "heic", "heif", "gif", "webp", "bmp", "tif", "tiff"].contains(ext),
           let image = UIImage(contentsOfFile: url.path) {
            previewItem = PreviewItem(image: image)
            return
        }
        previewOffice(url)
    }

    /// Office 等无法本地渲染的文件交给服务端转 PDF 再预览，和实际打印效果一致。
    private func previewOffice(_ url: URL) {
        guard let data = try? Data(contentsOf: url) else {
            message = "无法读取文件"
            isError = true
            return
        }
        let config = cfg
        let opts = options
        let ext = url.pathExtension.lowercased()
        let name = url.lastPathComponent
        message = ""
        isError = false
        busy = true
        progressText = "正在转换预览…"
        Task { @MainActor in
            do {
                let pdf = try await APIClient.convert(config, data: data, filename: name, ext: ext,
                                                      orientation: opts.orientation, paper: opts.paperSize)
                previewItem = PreviewItem(data: pdf)
            } catch {
                message = error.localizedDescription
                isError = true
            }
            progressText = ""
            busy = false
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
            var prepared: URL?
            var converted = false
            do {
                progressText = "正在准备文档…"
                let (pdfURL, name) = try await APIClient.preparePDFFile(cfg, fileURL: file.url, options: opts)
                prepared = pdfURL
                converted = pdfURL != file.url

                progressText = "正在拆分奇偶页…"
                let dir = FileManager.default.temporaryDirectory
                let oddURL = dir.appendingPathComponent("duplex_odd_\(UUID().uuidString).pdf")
                let evenURL = dir.appendingPathComponent("duplex_even_\(UUID().uuidString).pdf")
                try PageTools.extract(pdfURL, to: oddURL, odd: true, descending: false)
                try PageTools.extract(pdfURL, to: evenURL, odd: false, descending: true)

                progressText = "正在打印奇数页（正序）…"
                var firstPass = opts
                firstPass.pageSet = "all"
                _ = try await APIClient.submitPrintFile(cfg, fileURL: oddURL, filename: name, options: firstPass)
                try? FileManager.default.removeItem(at: oddURL)

                duplexFile = evenURL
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
            if converted, let prepared { try? FileManager.default.removeItem(at: prepared) }
            busy = false
            loadInfo()
        }
    }

    private func continueDuplex() {
        guard let evenURL = duplexFile else { return }
        let name = duplexName.isEmpty ? "duplex.pdf" : duplexName
        message = ""
        isError = false
        busy = true
        let opts = options
        Task { @MainActor in
            do {
                progressText = "正在打印偶数页（倒序）…"
                var secondPass = opts
                secondPass.pageSet = "all"
                _ = try await APIClient.submitPrintFile(cfg, fileURL: evenURL, filename: name, options: secondPass)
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
            loadInfo()
        }
    }

    private func composeAndDo(printAfter: Bool) {
        let opts = options
        let modeValue = mode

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
