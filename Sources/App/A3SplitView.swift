import SwiftUI
import PDFKit

/// A3 分割 A4 / 自由分割：把一张大图或 PDF 按网格切成多块，每块单独占一页 A4
struct A3SplitView: View {
    @AppStorage("server", store: SharedDefaults.store) private var server = ""
    @AppStorage("username", store: SharedDefaults.store) private var username = "admin"
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = "http://localhost:631/printers/M1213nf"

    @State private var source = "image"      // image | pdf
    @State private var split = "v"           // v 左右切 | h 上下切 | grid 自由
    @State private var image: UIImage?
    @State private var pdfURL: URL?
    @State private var pdfPages = 0
    @State private var rows = 2
    @State private var cols = 2
    @State private var showPhoto = false
    @State private var showDoc = false
    @State private var busy = false
    @State private var message = ""
    @State private var isError = false
    @State private var previewItem: PreviewItem?
    @State private var previewImage: UIImage?

    private var cfg: ServerConfig {
        ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
    }

    private var grid: (rows: Int, cols: Int) {
        switch split {
        case "v": return (1, 2)
        case "h": return (2, 1)
        default: return (max(1, rows), max(1, cols))
        }
    }

    private var tileCount: Int { grid.rows * grid.cols }

    private var canPrint: Bool {
        if busy || server.isEmpty || password.isEmpty { return false }
        return source == "image" ? image != nil : pdfURL != nil
    }

    var body: some View {
        Form {
            Section(header: Text("分割来源")) {
                Picker("来源", selection: $source) {
                    Text("图片分割").tag("image")
                    Text("PDF 分割").tag("pdf")
                }
                .pickerStyle(.segmented)

                if source == "image" {
                    Button {
                        showPhoto = true
                    } label: {
                        HStack {
                            Image(systemName: "photo")
                            Text(image == nil ? "选择图片（相册）" : "重新选择图片")
                            Spacer()
                            if image != nil {
                                Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                            }
                        }
                    }
                    if let image = image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 160)
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    Button {
                        showDoc = true
                    } label: {
                        HStack {
                            Image(systemName: "doc")
                            Text(pdfURL == nil ? "选择 PDF" : "重新选择 PDF")
                            Spacer()
                            if let url = pdfURL {
                                Text("\(pdfPages) 页").font(.caption).foregroundColor(.secondary)
                                Text(url.lastPathComponent).font(.caption).foregroundColor(.secondary)
                            }
                        }
                    }
                }
            }

            Section(header: Text("分割方式"), footer: Text(footerText)) {
                Picker("方式", selection: $split) {
                    Text("A3 分割 A4（左右）").tag("v")
                    Text("A3 分割 A4（上下）").tag("h")
                    Text("自由分割").tag("grid")
                }
                if split == "grid" {
                    Stepper("列数：\(cols)", value: $cols, in: 1...6)
                    Stepper("行数：\(rows)", value: $rows, in: 1...6)
                }
            }

            Section {
                Button {
                    previewItem = buildPDF().map { PreviewItem(data: $0) }
                } label: {
                    HStack {
                        Image(systemName: "eye")
                        Text("预览分割结果")
                        Spacer()
                    }
                }
                .buttonStyle(SecondaryActionButtonStyle())
                .disabled(!canPrint)

                if let image = previewImage {
                    Button {
                        previewItem = buildPDF().map { PreviewItem(data: $0) }
                    } label: {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 240)
                            .frame(maxWidth: .infinity)
                    }
                }

                Button {
                    startPrint()
                } label: {
                    HStack {
                        Spacer()
                        Text(busy ? "正在提交…" : "分割并打印").bold()
                        Spacer()
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!canPrint)

                if !message.isEmpty {
                    Text(message).font(.footnote).foregroundColor(isError ? .red : .green)
                }
            } header: {
                Text("输出")
            } footer: {
                Text("每块单独一页 A4，按 A4 纸张打印")
            }
        }
        .navigationTitle("A3 分割 A4")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: source) { _ in refreshPreview() }
        .onChange(of: split) { _ in refreshPreview() }
        .onChange(of: rows) { _ in refreshPreview() }
        .onChange(of: cols) { _ in refreshPreview() }
        .sheet(isPresented: $showPhoto) {
            PhotoPicker { picked in
                image = picked
                refreshPreview()
            }
        }
        .sheet(isPresented: $showDoc) {
            DocumentPicker { urls in
                guard let url = urls.first else { return }
                let dest = FileManager.default.temporaryDirectory
                    .appendingPathComponent("split_\(UUID().uuidString.prefix(8)).pdf")
                try? FileManager.default.removeItem(at: dest)
                if (try? FileManager.default.copyItem(at: url, to: dest)) != nil {
                    pdfURL = dest
                    pdfPages = PDFDocument(url: dest)?.pageCount ?? 0
                    refreshPreview()
                }
            }
        }
        .sheet(item: $previewItem) { item in
            NavigationView {
                PreviewSheet(item: item)
                    .navigationTitle("分割预览")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("完成") { previewItem = nil }
                        }
                    }
            }
        }
    }

    private func buildPDF() -> Data? {
        let g = grid
        if source == "image", let img = image {
            return A3Splitter.splitImage(img, rows: g.rows, cols: g.cols)
        }
        if source == "pdf", let url = pdfURL, let data = try? Data(contentsOf: url) {
            return A3Splitter.splitPDF(data, rows: g.rows, cols: g.cols)
        }
        return nil
    }

    private func refreshPreview() {
        guard let data = buildPDF(), let doc = PDFDocument(data: data), let page = doc.page(at: 0) else {
            previewImage = nil
            return
        }
        let bounds = page.bounds(for: .mediaBox)
        let scale: CGFloat = 1.5
        let size = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        previewImage = UIGraphicsImageRenderer(size: size, format: format).image { c in
            UIColor.white.setFill()
            c.fill(CGRect(origin: .zero, size: size))
            let g = c.cgContext
            g.translateBy(x: 0, y: size.height)
            g.scaleBy(x: scale, y: -scale)
            page.draw(with: .mediaBox, to: g)
        }
    }

    private var footerText: String {
        switch split {
        case "v": return "整图左右对半切成 2 块，每块一页 A4"
        case "h": return "整图上下对半切成 2 块，每块一页 A4"
        default: return "按 \(cols) 列 × \(rows) 行切成 \(tileCount) 块，每块一页 A4"
        }
    }

    private func startPrint() {
        message = ""
        isError = false
        guard let data = buildPDF() else {
            message = "生成失败，请检查文件"
            isError = true
            return
        }
        busy = true
        let name = source == "image" ? "A3分割.pdf" : "PDF分割.pdf"
        let opts = PrintOptions()
        Task { @MainActor in
            do {
                let r = try await APIClient.printPDF(cfg, data: data, filename: name, options: opts)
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

enum A3Splitter {
    static let a4 = CGSize(width: 595.28, height: 841.89)

    static func splitImage(_ image: UIImage, rows: Int, cols: Int) -> Data? {
        guard let cg = image.normalizedCGImage() else { return nil }
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: a4))
        return renderer.pdfData { ctx in
            for r in 0..<rows {
                for c in 0..<cols {
                    let w = CGFloat(cg.width) / CGFloat(cols)
                    let h = CGFloat(cg.height) / CGFloat(rows)
                    let rect = CGRect(x: CGFloat(c) * w, y: CGFloat(r) * h, width: w, height: h)
                    guard let tile = cg.cropping(to: rect) else { continue }
                    ctx.beginPage()
                    drawFit(UIImage(cgImage: tile), context: ctx.cgContext)
                }
            }
        }
    }

    static func splitPDF(_ data: Data, rows: Int, cols: Int) -> Data? {
        guard let doc = PDFDocument(data: data), doc.pageCount > 0 else { return nil }
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: a4))
        let scale: CGFloat = 2
        return renderer.pdfData { ctx in
            for index in 0..<doc.pageCount {
                guard let page = doc.page(at: index) else { continue }
                let box = page.bounds(for: .mediaBox)
                let pxW = max(1, Int(box.width * scale))
                let pxH = max(1, Int(box.height * scale))
                let format = UIGraphicsImageRendererFormat.default()
                format.scale = 1
                let rendered = UIGraphicsImageRenderer(size: CGSize(width: pxW, height: pxH), format: format).image { c in
                    UIColor.white.setFill()
                    c.fill(CGRect(x: 0, y: 0, width: pxW, height: pxH))
                    let g = c.cgContext
                    g.translateBy(x: 0, y: CGFloat(pxH))
                    g.scaleBy(x: scale, y: -scale)
                    page.draw(with: .mediaBox, to: g)
                }
                guard let cg = rendered.cgImage else { continue }
                for r in 0..<rows {
                    for c in 0..<cols {
                        let w = CGFloat(cg.width) / CGFloat(cols)
                        let h = CGFloat(cg.height) / CGFloat(rows)
                        let rect = CGRect(x: CGFloat(c) * w, y: CGFloat(r) * h, width: w, height: h)
                        guard let tile = cg.cropping(to: rect) else { continue }
                        ctx.beginPage()
                        drawFit(UIImage(cgImage: tile), context: ctx.cgContext)
                    }
                }
            }
        }
    }

    private static func drawFit(_ image: UIImage, context: CGContext) {
        let page = CGRect(origin: .zero, size: a4)
        UIColor.white.setFill()
        context.fill(page)
        let iw = max(image.size.width, 1)
        let ih = max(image.size.height, 1)
        let s = min(page.width / iw, page.height / ih)
        let w = iw * s
        let h = ih * s
        let rect = CGRect(x: (page.width - w) / 2, y: (page.height - h) / 2, width: w, height: h)
        image.draw(in: rect)
    }
}

private extension UIImage {
    func normalizedCGImage() -> CGImage? {
        if imageOrientation == .up, let cg = cgImage { return cg }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let size = self.size
        guard size.width > 0, size.height > 0 else { return cgImage }
        let img = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: size))
        }
        return img.cgImage
    }
}
