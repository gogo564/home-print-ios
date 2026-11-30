import SwiftUI
import PhotosUI
import PDFKit
import Vision
import CoreImage
import CoreImage.CIFilterBuiltins

/// 证件照模板：按真实物理尺寸排版打印（1mm = 72/25.4 pt）
struct CertTemplate: Identifiable {
    let id: String
    let name: String
    let widthMM: CGFloat
    let heightMM: CGFloat
    let needsBack: Bool
    let fill: Bool
    let defaultCopies: Int

    static let all: [CertTemplate] = [
        CertTemplate(id: "idcard", name: "身份证（正反）", widthMM: 85.6, heightMM: 54, needsBack: true, fill: false, defaultCopies: 1),
        CertTemplate(id: "social", name: "社保卡/医保", widthMM: 85.6, heightMM: 54, needsBack: false, fill: false, defaultCopies: 1),
        CertTemplate(id: "driver", name: "驾驶证", widthMM: 88, heightMM: 60, needsBack: false, fill: false, defaultCopies: 1),
        CertTemplate(id: "passport", name: "护照（33×48）", widthMM: 33, heightMM: 48, needsBack: false, fill: true, defaultCopies: 6),
        CertTemplate(id: "hkmo", name: "港澳通行证（33×48）", widthMM: 33, heightMM: 48, needsBack: false, fill: true, defaultCopies: 6),
        CertTemplate(id: "visa", name: "签证（51×51）", widthMM: 51, heightMM: 51, needsBack: false, fill: true, defaultCopies: 6),
        CertTemplate(id: "custom", name: "自定义", widthMM: 85.6, heightMM: 54, needsBack: false, fill: true, defaultCopies: 1)
    ]
}

struct CertView: View {
    @AppStorage("server", store: SharedDefaults.store) private var server = ""
    @AppStorage("username", store: SharedDefaults.store) private var username = "admin"
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = "http://localhost:631/printers/M1213nf"

    @State private var templateId = "idcard"
    @State private var front: UIImage?
    @State private var back: UIImage?
    @State private var copies = 1
    @State private var customW = "85.6"
    @State private var customH = "54"
    @State private var showPicker = false
    @State private var previewItem: PreviewItem?
    @State private var previewImage: UIImage?
    @State private var note = ""
    @State private var autoCrop = true
    @State private var enhance = "auto"
    @State private var rawFront: UIImage?
    @State private var rawBack: UIImage?
    @State private var busy = false
    @State private var message = ""
    @State private var isError = false

    private var template: CertTemplate {
        CertTemplate.all.first { $0.id == templateId } ?? CertTemplate.all[0]
    }

    private var cfg: ServerConfig {
        ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
    }

    private var sizeMM: CGSize {
        if templateId == "custom" {
            let w = Double(customW) ?? 85.6
            let h = Double(customH) ?? 54
            return CGSize(width: CGFloat(max(w, 1)), height: CGFloat(max(h, 1)))
        }
        return CGSize(width: template.widthMM, height: template.heightMM)
    }

    private var canPrint: Bool {
        if busy || server.isEmpty || password.isEmpty { return false }
        if template.needsBack { return front != nil && back != nil }
        return front != nil
    }

    var body: some View {
        Form {
            Section(header: Text("证件类型"), footer: Text("按真实尺寸打印：\(fmt(sizeMM.width)) × \(fmt(sizeMM.height)) mm")) {
                Picker("类型", selection: $templateId) {
                    ForEach(CertTemplate.all) { t in
                        Text(t.name).tag(t.id)
                    }
                }
                .onChange(of: templateId) { _ in
                    front = nil
                    back = nil
                    previewImage = nil
                    copies = template.defaultCopies
                }

                if templateId == "custom" {
                    HStack {
                        Text("宽(mm)")
                        TextField("85.6", text: $customW).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .onChange(of: customW) { _ in refreshPreview() }
                    }
                    HStack {
                        Text("高(mm)")
                        TextField("54", text: $customH).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .onChange(of: customH) { _ in refreshPreview() }
                    }
                }
            }

            Section(header: Text(template.needsBack ? "照片（一次选两张：第 1 张正面、第 2 张反面）" : "照片"),
                    footer: Text(note)) {
                Button {
                    showPicker = true
                } label: {
                    HStack {
                        Image(systemName: "photo.badge.plus")
                        Text(template.needsBack ? "选择正反面两张" : "选择图片")
                        Spacer()
                    }
                }

                Toggle("自动裁边校正", isOn: $autoCrop)
                    .onChange(of: autoCrop) { _ in reprocessAll() }

                Picker("增强", selection: $enhance) {
                    Text("原图").tag("none")
                    Text("增强").tag("auto")
                    Text("灰度").tag("gray")
                }
                .onChange(of: enhance) { _ in reprocessAll() }

                if template.needsBack {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 6) {
                            thumb(front, title: "正面")
                            Button("旋转 90°") {
                                front = front.map(CertImage.rotated)
                                refreshPreview()
                            }
                            .font(.caption)
                            .buttonStyle(.borderless)
                            .disabled(front == nil)
                        }
                        VStack(spacing: 6) {
                            thumb(back, title: "反面")
                            Button("旋转 90°") {
                                back = back.map(CertImage.rotated)
                                refreshPreview()
                            }
                            .font(.caption)
                            .buttonStyle(.borderless)
                            .disabled(back == nil)
                        }
                        if front != nil && back != nil {
                            Button("对调") {
                                let tmp = front
                                front = back
                                back = tmp
                                refreshPreview()
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                } else if let front = front {
                    Image(uiImage: front)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 160)
                        .frame(maxWidth: .infinity)
                    Button("旋转 90°") {
                        self.front = CertImage.rotated(front)
                        refreshPreview()
                    }
                    .font(.caption)
                }
            }

            Section {
                Stepper("份数：\(copies)", value: $copies, in: 1...24)
                    .onChange(of: copies) { _ in refreshPreview() }
            } footer: {
                Text("卡片类按真实尺寸平铺，照片类自动裁剪填满；超过一页会自动分页")
            }

            Section {
                Button {
                    previewTapped()
                } label: {
                    HStack {
                        Image(systemName: "eye")
                        Text("预览排版")
                        Spacer()
                    }
                }
                .disabled(!canPrint)

                if let image = previewImage {
                    Button {
                        previewTapped()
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
                        Text(busy ? "正在提交…" : "打印证件照").bold()
                        Spacer()
                    }
                }
                .disabled(!canPrint)

                if !message.isEmpty {
                    Text(message).font(.footnote).foregroundColor(isError ? .red : .green)
                }
            }
        }
        .navigationTitle("证件照打印")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPicker) {
            MultiPhotoPicker(limit: template.needsBack ? 2 : 1) { images in
                applyPicked(images)
            }
        }
        .sheet(item: $previewItem) { item in
            NavigationView {
                PreviewSheet(item: item)
                    .navigationTitle("排版预览")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("完成") { previewItem = nil }
                        }
                    }
            }
        }
    }

    private func applyPicked(_ images: [UIImage]) {
        guard let first = images.first else { return }
        rawFront = CertImage.normalizedForUse(first)
        rawBack = images.count > 1 ? CertImage.normalizedForUse(images[1]) : nil
        reprocessAll()
    }

    private func reprocessAll() {
        guard let raw = rawFront else { return }
        let needsBack = template.needsBack
        let ratio = max(sizeMM.width, sizeMM.height) / max(min(sizeMM.width, sizeMM.height), 1)
        let crop = autoCrop
        let mode = enhance
        let rawB = rawBack
        note = crop ? "正在识别证件边缘…" : ""
        DispatchQueue.global(qos: .userInitiated).async {
            var results: [(UIImage, Bool)] = []
            results.append(CertImage.process(raw, expectedRatio: ratio, autoCrop: crop, enhance: mode))
            if needsBack, let rawB = rawB {
                results.append(CertImage.process(rawB, expectedRatio: ratio, autoCrop: crop, enhance: mode))
            }
            DispatchQueue.main.async {
                if needsBack {
                    front = results.first?.0
                    back = results.count > 1 ? results[1].0 : nil
                } else {
                    front = results.first?.0
                }
                let missed = results.contains { !$0.1 }
                note = crop ? (missed ? "未识别到证件边缘，已使用原图（可手动旋转）" : "已自动裁边校正") : ""
                refreshPreview()
            }
        }
    }

    private func buildPDF() -> Data? {
        guard let frontImage = front else { return nil }
        return CertLayout.pdf(front: frontImage,
                              back: template.needsBack ? back : nil,
                              sizeMM: sizeMM,
                              copies: copies,
                              fill: template.fill)
    }

    private func previewTapped() {
        guard let data = buildPDF() else { return }
        previewItem = PreviewItem(data: data)
    }

    private func refreshPreview() {
        guard canPrint, let data = buildPDF(),
              let doc = PDFDocument(data: data), let page = doc.page(at: 0) else {
            previewImage = nil
            return
        }
        let bounds = page.bounds(for: .mediaBox)
        let scale: CGFloat = 2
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

    private func thumb(_ image: UIImage?, title: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [5]))
            if let image = image {
                Image(uiImage: image).resizable().scaledToFit().padding(4)
            } else {
                Text(title).font(.caption).foregroundColor(.secondary)
            }
        }
        .frame(height: 84)
        .frame(maxWidth: .infinity)
    }

    private func fmt(_ v: CGFloat) -> String {
        String(format: "%.1f", Double(v))
    }

    private func startPrint() {
        guard let frontImage = front else { return }
        message = ""
        isError = false
        guard let pdf = CertLayout.pdf(front: frontImage,
                                       back: template.needsBack ? back : nil,
                                       sizeMM: sizeMM,
                                       copies: copies,
                                       fill: template.fill) else {
            message = "生成失败"
            isError = true
            return
        }
        busy = true
        var opts = PrintOptions()
        opts.paperSize = "A4"
        opts.orientation = "portrait"
        opts.printScaling = "none"
        Task { @MainActor in
            do {
                let r = try await APIClient.printPDF(cfg, data: pdf, filename: "证件照.pdf", options: opts)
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

enum CertLayout {
    static let mmToPt: CGFloat = 72.0 / 25.4

    static func pdf(front: UIImage, back: UIImage?, sizeMM: CGSize, copies: Int, fill: Bool) -> Data? {
        let page = CGSize(width: 595.28, height: 841.89)
        let margin: CGFloat = 28
        let gap: CGFloat = 8
        let card = CGSize(width: sizeMM.width * mmToPt, height: sizeMM.height * mmToPt)
        let tile = CGSize(width: card.width, height: back == nil ? card.height : card.height * 2 + gap)
        let usableW = page.width - margin * 2
        let usableH = page.height - margin * 2
        let cols = max(1, Int((usableW + gap) / (tile.width + gap)))
        let rows = max(1, Int((usableH + gap) / (tile.height + gap)))
        let perPage = cols * rows
        let total = max(1, copies)

        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: page))
        return renderer.pdfData { ctx in
            var placed = 0
            while placed < total {
                ctx.beginPage()
                UIColor.white.setFill()
                ctx.cgContext.fill(CGRect(origin: .zero, size: page))
                let count = min(perPage, total - placed)
                let usedCols = min(cols, count)
                let usedRows = Int(ceil(Double(count) / Double(cols)))
                let gridW = CGFloat(usedCols) * tile.width + CGFloat(usedCols - 1) * gap
                let gridH = CGFloat(usedRows) * tile.height + CGFloat(usedRows - 1) * gap
                let ox = (page.width - gridW) / 2
                let oy = (page.height - gridH) / 2
                for k in 0..<count {
                    let r = k / cols
                    let c = k % cols
                    let x = ox + CGFloat(c) * (tile.width + gap)
                    let y = oy + CGFloat(r) * (tile.height + gap)
                    if let backImage = back {
                        draw(front, in: CGRect(x: x, y: y, width: card.width, height: card.height), fill: false)
                        draw(backImage, in: CGRect(x: x, y: y + card.height + gap, width: card.width, height: card.height), fill: false)
                    } else {
                        draw(front, in: CGRect(x: x, y: y, width: card.width, height: card.height), fill: fill)
                    }
                }
                placed += count
            }
        }
    }

    private static func oriented(_ image: UIImage, landscape: Bool) -> UIImage {
        let isLandscape = image.size.width >= image.size.height
        if isLandscape == landscape { return image }
        let newSize = CGSize(width: image.size.height, height: image.size.width)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: format).image { c in
            let g = c.cgContext
            g.translateBy(x: newSize.width / 2, y: newSize.height / 2)
            g.rotate(by: .pi / 2)
            image.draw(in: CGRect(x: -image.size.width / 2,
                                  y: -image.size.height / 2,
                                  width: image.size.width,
                                  height: image.size.height))
        }
    }

    private static func draw(_ image: UIImage, in rect: CGRect, fill: Bool) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let img = oriented(image, landscape: rect.width >= rect.height)
        ctx.saveGState()
        UIBezierPath(rect: rect).addClip()
        let iw = max(img.size.width, 1)
        let ih = max(img.size.height, 1)
        let scale = fill ? max(rect.width / iw, rect.height / ih) : min(rect.width / iw, rect.height / ih)
        let w = iw * scale
        let h = ih * scale
        img.draw(in: CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h))
        ctx.restoreGState()
    }
}

/// 证件照片预处理：先纠正 EXIF 方向，再用 Vision 找证件四角做透视校正（自动裁边 + 转正）
enum CertImage {
    private static let ciContext = CIContext()

    static func process(_ image: UIImage, expectedRatio: CGFloat, autoCrop: Bool, enhance: String) -> (UIImage, Bool) {
        let base = normalized(image)
        var out = base
        var detected = false
        if autoCrop, let corrected = detectAndCorrect(base, expectedRatio: expectedRatio) {
            out = corrected
            detected = true
        }
        if enhance != "none" {
            out = enhanced(out, mode: enhance)
        }
        return (out, detected)
    }

    /// 文档增强：提高对比度、去灰底，灰度模式进一步压制彩色噪点
    private static func enhanced(_ image: UIImage, mode: String) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let input = CIImage(cgImage: cg)
        let controls = CIFilter.colorControls()
        controls.inputImage = input
        controls.contrast = 1.25
        controls.brightness = 0.03
        controls.saturation = mode == "gray" ? 0 : 1.05
        guard let output = controls.outputImage,
              let outCG = ciContext.createCGImage(output, from: output.extent) else { return image }
        return UIImage(cgImage: outCG, scale: image.scale, orientation: .up)
    }

    static func normalizedForUse(_ image: UIImage) -> UIImage {
        normalized(image)
    }

    static func rotated(_ image: UIImage) -> UIImage {
        let size = CGSize(width: image.size.height, height: image.size.width)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: size, format: format).image { c in
            let g = c.cgContext
            g.translateBy(x: size.width / 2, y: size.height / 2)
            g.rotate(by: .pi / 2)
            image.draw(in: CGRect(x: -image.size.width / 2,
                                  y: -image.size.height / 2,
                                  width: image.size.width,
                                  height: image.size.height))
        }
    }

    private static func normalized(_ image: UIImage) -> UIImage {
        if image.imageOrientation == .up { return image }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    private static func detectAndCorrect(_ image: UIImage, expectedRatio: CGFloat) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        var observation: VNRectangleObservation?

        // 优先使用文档分割（专为扫描设计，比矩形检测稳）
        let docRequest = VNDetectDocumentSegmentationRequest()
        if (try? handler.perform([docRequest])) != nil {
            observation = docRequest.results?.first
        }

        // 回退到矩形检测
        if observation == nil {
            let request = VNDetectRectanglesRequest()
            request.maximumObservations = 1
            request.minimumConfidence = 0.6
            request.minimumAspectRatio = 0.5
            request.maximumAspectRatio = 1.0
            request.quadratureTolerance = 40
            request.minimumSize = 0.15
            try? handler.perform([request])
            observation = request.results?.first
        }

        guard let obs = observation else { return nil }
        // 面积校验：检测框太小说明识别到的是证件内部的图案（例如国徽），弃用
        let box = obs.boundingBox
        let boxArea = box.width * box.height
        guard boxArea >= 0.25 else { return nil }
        let ci = CIImage(cgImage: cg)
        let w = ci.extent.width
        let h = ci.extent.height
        // Vision 坐标原点在左下，与 CIImage 一致
        func p(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * w, y: point.y * h) }
        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = ci
        filter.topLeft = p(obs.topLeft)
        filter.topRight = p(obs.topRight)
        filter.bottomLeft = p(obs.bottomLeft)
        filter.bottomRight = p(obs.bottomRight)
        guard let output = filter.outputImage,
              let outCG = ciContext.createCGImage(output, from: output.extent) else { return nil }
        // 长宽比校验：校正结果必须接近模板比例，否则视为误识别
        let ow = output.extent.width
        let oh = output.extent.height
        guard ow > 1, oh > 1, expectedRatio > 1 else { return nil }
        let ratio = max(ow, oh) / min(ow, oh)
        guard abs(ratio - expectedRatio) / expectedRatio <= 0.3 else { return nil }
        return UIImage(cgImage: outCG, scale: image.scale, orientation: .up)
    }
}

/// 多选照片（按选择顺序），用于身份证正反面一次选 2 张
struct MultiPhotoPicker: UIViewControllerRepresentable {
    var limit: Int
    var onPick: ([UIImage]) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .images
        config.selectionLimit = limit
        config.selection = .ordered
        let vc = PHPickerViewController(configuration: config)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let parent: MultiPhotoPicker
        init(_ parent: MultiPhotoPicker) { self.parent = parent }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard !results.isEmpty else { return }
            let group = DispatchGroup()
            var images = [UIImage?](repeating: nil, count: results.count)
            for (i, r) in results.enumerated() {
                guard r.itemProvider.canLoadObject(ofClass: UIImage.self) else { continue }
                group.enter()
                r.itemProvider.loadObject(ofClass: UIImage.self) { obj, _ in
                    images[i] = obj as? UIImage
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                self.parent.onPick(images.compactMap { $0 })
            }
        }
    }
}
