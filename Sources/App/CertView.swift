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

    private enum Side { case front, back }

    private struct CropTarget: Identifiable {
        let id = UUID()
        let side: Side
        let image: UIImage
        let quad: CropQuad?
    }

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
    @State private var watermarkOn = false
    @State private var watermarkText = "仅供办理业务使用"

    @State private var rawFront: UIImage?
    @State private var rawBack: UIImage?
    @State private var cropFront: UIImage?
    @State private var cropBack: UIImage?
    @State private var pendingCrops: [CropTarget] = []
    @State private var cropTarget: CropTarget?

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

    private var cardRatio: CGFloat {
        max(sizeMM.width, sizeMM.height) / max(min(sizeMM.width, sizeMM.height), 1)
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
                    resetImages()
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
                        if front != nil {
                            Text("重新选择").font(.caption).foregroundColor(.secondary)
                        }
                    }
                }

                Toggle("自动识别并矫正边缘", isOn: $autoCrop)
                    .onChange(of: autoCrop) { on in
                        if on {
                            beginCrop()
                        } else {
                            cropFront = nil
                            cropBack = nil
                            finishImages()
                        }
                    }

                Picker("增强", selection: $enhance) {
                    Text("原图").tag("none")
                    Text("增强").tag("auto")
                    Text("灰度").tag("gray")
                    Text("黑白").tag("bw")
                }
                .onChange(of: enhance) { _ in finishImages() }

                if template.needsBack {
                    HStack(alignment: .top, spacing: 12) {
                        sideColumn(title: "正面", side: .front, image: front)
                        sideColumn(title: "反面", side: .back, image: back)
                    }
                    if front != nil && back != nil {
                        Button("对调正反面") { swapSides() }
                            .buttonStyle(SecondaryActionButtonStyle())
                    }
                } else if let front = front {
                    Image(uiImage: front)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 160)
                        .frame(maxWidth: .infinity)
                    HStack(spacing: 12) {
                        Button("旋转 90°") { rotate(.front) }
                            .buttonStyle(SecondaryActionButtonStyle())
                        if rawFront != nil {
                            Button("调整边缘") { reopenCrop(.front) }
                                .buttonStyle(SecondaryActionButtonStyle())
                        }
                    }
                }
            }

            Section {
                Stepper("份数：\(copies)", value: $copies, in: 1...24)
                    .onChange(of: copies) { _ in refreshPreview() }
            } footer: {
                Text("卡片类按真实尺寸平铺，照片类自动裁剪填满；超过一页会自动分页")
            }

            Section(header: Text("防盗水印")) {
                Toggle("添加水印", isOn: $watermarkOn)
                    .onChange(of: watermarkOn) { _ in refreshPreview() }
                if watermarkOn {
                    TextField("水印文字", text: $watermarkText)
                        .onChange(of: watermarkText) { _ in refreshPreview() }
                }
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
                .buttonStyle(SecondaryActionButtonStyle())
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
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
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
        .sheet(item: $cropTarget) { target in
            CertCropView(image: target.image,
                         title: target.side == .front ? "调整正面边缘" : "调整反面边缘",
                         expectedRatio: cardRatio,
                         initialQuad: target.quad,
                         onConfirm: { image in
                             if target.side == .front { cropFront = image } else { cropBack = image }
                             advanceCrop()
                         },
                         onSkip: {
                             if target.side == .front { cropFront = nil } else { cropBack = nil }
                             advanceCrop()
                         })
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

    // MARK: - 子视图

    private func sideColumn(title: String, side: Side, image: UIImage?) -> some View {
        VStack(spacing: 6) {
            thumb(image, title: title)
            HStack(spacing: 12) {
                Button {
                    rotate(side)
                } label: {
                    Image(systemName: "rotate.right")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .disabled(image == nil)
                Button {
                    reopenCrop(side)
                } label: {
                    Image(systemName: "crop")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .disabled(rawImage(side) == nil)
            }
            .buttonStyle(.borderless)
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

    // MARK: - 取图与处理

    private func rawImage(_ side: Side) -> UIImage? {
        side == .front ? rawFront : rawBack
    }

    private func applyPicked(_ images: [UIImage]) {
        guard let first = images.first else { return }
        var f = CertImage.normalizedForUse(first)
        var b = images.count > 1 ? CertImage.normalizedForUse(images[1]) : nil

        // 人像检测：正面才有头像，顺序反了就自动换过来
        if template.needsBack, let bImg = b, !CertImage.hasFace(f), CertImage.hasFace(bImg) {
            b = f
            f = bImg
            note = "已按人像自动判定正反面，可用「对调正反面」修正"
        } else {
            note = ""
        }

        rawFront = f
        rawBack = b
        cropFront = nil
        cropBack = nil
        pendingCrops = []

        if autoCrop {
            beginCrop()
        } else {
            finishImages()
        }
    }

    /// 自动检测两张图边缘，然后依次进入四角微调
    private func beginCrop() {
        guard let rf = rawFront else { return }
        let rb = rawBack
        note = "正在识别证件边缘…"
        DispatchQueue.global(qos: .userInitiated).async {
            let qf = CertImage.detectQuad(rf)
            let qb = rb.flatMap { CertImage.detectQuad($0) }
            DispatchQueue.main.async {
                var list = [CropTarget(side: .front, image: rf, quad: qf)]
                if let rb = rb {
                    list.append(CropTarget(side: .back, image: rb, quad: qb))
                }
                if qf == nil {
                    note = "未识别到正面边缘，可手动拖动四角"
                } else if template.needsBack && qb == nil {
                    note = "已识别正面，反面需手动调整四角"
                } else {
                    note = ""
                }
                pendingCrops = Array(list.dropFirst())
                // 等照片选择器完全收起再弹调整界面，避免两个 sheet 冲突
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                    cropTarget = list.first
                }
            }
        }
    }

    private func advanceCrop() {
        cropTarget = nil
        if pendingCrops.isEmpty {
            finishImages()
            return
        }
        let next = pendingCrops.removeFirst()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            cropTarget = next
        }
    }

    private func reopenCrop(_ side: Side) {
        guard let raw = rawImage(side) else { return }
        pendingCrops = []
        DispatchQueue.global(qos: .userInitiated).async {
            let q = CertImage.detectQuad(raw)
            DispatchQueue.main.async {
                cropTarget = CropTarget(side: side, image: raw, quad: q)
            }
        }
    }

    /// 用（校正过的）原图 + 当前滤镜生成最终图片
    private func finishImages() {
        guard let rf = rawFront else { return }
        let rb = template.needsBack ? rawBack : nil
        let srcF = cropFront ?? rf
        let srcB = rb.map { cropBack ?? $0 }
        let mode = enhance
        DispatchQueue.global(qos: .userInitiated).async {
            let f = CertImage.finish(srcF, enhance: mode)
            let b = srcB.map { CertImage.finish($0, enhance: mode) }
            DispatchQueue.main.async {
                front = f
                back = b
                refreshPreview()
            }
        }
    }

    private func rotate(_ side: Side) {
        if let c = side == .front ? cropFront : cropBack {
            if side == .front { cropFront = CertImage.rotated(c) } else { cropBack = CertImage.rotated(c) }
        } else if let r = rawImage(side) {
            if side == .front { rawFront = CertImage.rotated(r) } else { rawBack = CertImage.rotated(r) }
        }
        finishImages()
    }

    private func swapSides() {
        let f = front, b = back
        front = b
        back = f
        let rf = rawFront, rb = rawBack
        rawFront = rb
        rawBack = rf
        let cf = cropFront, cb = cropBack
        cropFront = cb
        cropBack = cf
        refreshPreview()
    }

    private func resetImages() {
        front = nil
        back = nil
        rawFront = nil
        rawBack = nil
        cropFront = nil
        cropBack = nil
        pendingCrops = []
        cropTarget = nil
        previewImage = nil
        note = ""
        message = ""
    }

    // MARK: - 排版与打印

    private func buildPDF() -> Data? {
        guard let frontImage = front else { return nil }
        return CertLayout.pdf(front: frontImage,
                              back: template.needsBack ? back : nil,
                              sizeMM: sizeMM,
                              copies: copies,
                              fill: template.fill,
                              watermark: watermarkOn ? watermarkText : nil)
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

    private func startPrint() {
        guard let frontImage = front else { return }
        message = ""
        isError = false
        guard let pdf = CertLayout.pdf(front: frontImage,
                                       back: template.needsBack ? back : nil,
                                       sizeMM: sizeMM,
                                       copies: copies,
                                       fill: template.fill,
                                       watermark: watermarkOn ? watermarkText : nil) else {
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

    static func pdf(front: UIImage,
                    back: UIImage?,
                    sizeMM: CGSize,
                    copies: Int,
                    fill: Bool,
                    watermark: String? = nil) -> Data? {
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
                    if let wm = watermark, !wm.isEmpty {
                        drawWatermark(wm, in: CGRect(x: x, y: y, width: tile.width, height: tile.height))
                    }
                }
                placed += count
            }
        }
    }

    private static func drawWatermark(_ text: String, in rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.saveGState()
        UIBezierPath(rect: rect).addClip()
        let fontSize = max(rect.height * 0.085, 8)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: fontSize, weight: .semibold),
            .foregroundColor: UIColor.black.withAlphaComponent(0.13)
        ]
        let str = text as NSString
        let textSize = str.size(withAttributes: attrs)
        ctx.translateBy(x: rect.midX, y: rect.midY)
        ctx.rotate(by: -22 * CGFloat.pi / 180)
        let stepX = textSize.width + max(fontSize * 2, 24)
        let stepY = textSize.height + max(fontSize * 2, 24)
        var y = -rect.height
        while y < rect.height {
            var x = -rect.width
            while x < rect.width {
                str.draw(at: CGPoint(x: x, y: y), withAttributes: attrs)
                x += stepX
            }
            y += stepY
        }
        ctx.restoreGState()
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

/// 证件照片预处理：方向纠正、边缘检测、透视校正、滤镜增强
enum CertImage {
    private static let ciContext = CIContext()

    static func normalizedForUse(_ image: UIImage) -> UIImage {
        normalized(image)
    }

    /// 只做增强，不做几何变换（几何已在四角微调里完成）
    static func finish(_ image: UIImage, enhance: String) -> UIImage {
        guard enhance != "none" else { return image }
        return enhanced(image, mode: enhance)
    }

    static func resized(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let base = normalized(image)
        let m = max(base.size.width, base.size.height)
        guard m > maxDimension, m > 1 else { return base }
        let scale = maxDimension / m
        let size = CGSize(width: base.size.width * scale, height: base.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            base.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// 是否检测到人脸（用于自动判断身份证正反面）
    static func hasFace(_ image: UIImage) -> Bool {
        guard let cg = normalized(image).cgImage else { return false }
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        let request = VNDetectFaceRectanglesRequest()
        guard (try? handler.perform([request])) != nil else { return false }
        return !(request.results?.isEmpty ?? true)
    }

    /// 检测证件四角，返回归一化坐标（原点左上）
    static func detectQuad(_ image: UIImage) -> CropQuad? {
        guard let cgImage = normalized(image).cgImage else { return nil }
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        var observation: VNRectangleObservation?

        // 文档分割专为扫描设计，比矩形检测稳
        let docRequest = VNDetectDocumentSegmentationRequest()
        if (try? handler.perform([docRequest])) != nil {
            observation = docRequest.results?.first
        }

        if observation == nil {
            let request = VNDetectRectanglesRequest()
            request.maximumObservations = 1
            request.minimumConfidence = 0.6
            request.minimumAspectRatio = 0.4
            request.maximumAspectRatio = 1.0
            request.quadratureTolerance = 40
            request.minimumSize = 0.15
            try? handler.perform([request])
            observation = request.results?.first
        }

        guard let obs = observation else { return nil }
        // 面积过小说明框到的是证件内部图案（例如国徽），不作为初始值
        let box = obs.boundingBox
        guard box.width * box.height >= 0.2 else { return nil }

        func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: 1 - p.y) }
        return CropQuad(tl: flip(obs.topLeft),
                        tr: flip(obs.topRight),
                        br: flip(obs.bottomRight),
                        bl: flip(obs.bottomLeft))
    }

    /// 按四角做透视校正
    static func correct(_ image: UIImage, quad: CropQuad) -> UIImage? {
        guard let cgImage = normalized(image).cgImage else { return nil }
        let ci = CIImage(cgImage: cgImage)
        let w = ci.extent.width
        let h = ci.extent.height
        guard w > 1, h > 1 else { return nil }
        // 归一化坐标（左上原点）转 CIImage 坐标（左下原点）
        func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * w, y: (1 - p.y) * h) }
        let filter = CIFilter.perspectiveCorrection()
        filter.inputImage = ci
        filter.topLeft = pt(quad.tl)
        filter.topRight = pt(quad.tr)
        filter.bottomLeft = pt(quad.bl)
        filter.bottomRight = pt(quad.br)
        guard let output = filter.outputImage,
              let outCG = ciContext.createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: outCG, scale: 1, orientation: .up)
    }

    /// 文档增强：提高对比度、去灰底；灰度/黑白进一步压制色彩
    private static func enhanced(_ image: UIImage, mode: String) -> UIImage {
        guard let cg = normalized(image).cgImage else { return image }
        let input = CIImage(cgImage: cg)
        let controls = CIFilter.colorControls()
        controls.inputImage = input
        if mode == "bw" {
            controls.contrast = 1.9
            controls.brightness = 0.06
            controls.saturation = 0
        } else if mode == "gray" {
            controls.contrast = 1.3
            controls.brightness = 0.03
            controls.saturation = 0
        } else {
            controls.contrast = 1.25
            controls.brightness = 0.03
            controls.saturation = 1.05
        }
        guard let output = controls.outputImage,
              let outCG = ciContext.createCGImage(output, from: output.extent) else { return image }
        return UIImage(cgImage: outCG, scale: image.scale, orientation: .up)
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
