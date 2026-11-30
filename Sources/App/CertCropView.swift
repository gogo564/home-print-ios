import SwiftUI

/// 归一化四角坐标（原点左上，y 向下，取值 0~1）
struct CropQuad: Equatable {
    var tl: CGPoint
    var tr: CGPoint
    var br: CGPoint
    var bl: CGPoint

    var points: [CGPoint] { [tl, tr, br, bl] }

    /// 默认取画幅内缩一圈，作为未识别到边缘时的初始位置
    static let inset = CropQuad(tl: CGPoint(x: 0.06, y: 0.06),
                                tr: CGPoint(x: 0.94, y: 0.06),
                                br: CGPoint(x: 0.94, y: 0.94),
                                bl: CGPoint(x: 0.06, y: 0.94))
}

/// 手动四角微调：显示原图 + 四个可拖动角点，实时给出透视矫正预览
struct CertCropView: View {
    let image: UIImage
    let title: String
    let expectedRatio: CGFloat
    let initialQuad: CropQuad?

    var onConfirm: (UIImage) -> Void
    var onSkip: () -> Void

    @State private var quad: CropQuad
    @State private var preview: UIImage?
    @State private var base: UIImage?
    @State private var hint: String
    @State private var pendingWork: DispatchWorkItem?

    init(image: UIImage,
         title: String,
         expectedRatio: CGFloat,
         initialQuad: CropQuad?,
         onConfirm: @escaping (UIImage) -> Void,
         onSkip: @escaping () -> Void) {
        self.image = image
        self.title = title
        self.expectedRatio = expectedRatio
        self.initialQuad = initialQuad
        self.onConfirm = onConfirm
        self.onSkip = onSkip
        _quad = State(initialValue: initialQuad ?? .inset)
        _hint = State(initialValue: initialQuad == nil
                      ? "未自动识别到边缘，请拖动四角对准证件"
                      : "已自动识别，可拖动四角微调")
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 10) {
                GeometryReader { geo in
                    let fitted = fitRect(in: geo.size)
                    ZStack {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: fitted.width, height: fitted.height)
                            .clipped()
                            .position(x: fitted.midX, y: fitted.midY)

                        dimPath(fitted: fitted, canvas: geo.size)
                            .fill(Color.black.opacity(0.45), style: FillStyle(eoFill: true))

                        polyPath(fitted: fitted)
                            .stroke(Color.accentColor, lineWidth: 2)

                        ForEach(0..<4, id: \.self) { i in
                            handle(index: i, fitted: fitted)
                        }
                    }
                    .coordinateSpace(name: "crop")
                }
                .background(Color.black)
                .cornerRadius(10)

                HStack(spacing: 10) {
                    if let preview = preview {
                        Image(uiImage: preview)
                            .resizable()
                            .scaledToFit()
                            .frame(height: 88)
                            .cornerRadius(6)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("矫正预览").font(.caption).foregroundColor(.secondary)
                        Text(hint)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 12) {
                    Button("自动检测") { detect() }
                    Button("重置") {
                        quad = .inset
                        schedulePreview()
                    }
                }
                .font(.subheadline)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { onSkip() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { confirm() }
                }
            }
            .onAppear {
                let b = CertImage.resized(image, maxDimension: 720)
                base = b
                schedulePreview(source: b)
            }
        }
    }

    // MARK: - 绘制

    private func fitRect(in size: CGSize) -> CGRect {
        let iw = max(image.size.width, 1)
        let ih = max(image.size.height, 1)
        let scale = min(size.width / iw, size.height / ih)
        let w = iw * scale
        let h = ih * scale
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    private func screenPoint(_ p: CGPoint, in fitted: CGRect) -> CGPoint {
        CGPoint(x: fitted.minX + p.x * fitted.width,
                y: fitted.minY + p.y * fitted.height)
    }

    private func polyPath(fitted: CGRect) -> Path {
        var path = Path()
        let pts = quad.points.map { screenPoint($0, in: fitted) }
        guard pts.count == 4 else { return path }
        path.move(to: pts[0])
        path.addLine(to: pts[1])
        path.addLine(to: pts[2])
        path.addLine(to: pts[3])
        path.closeSubpath()
        return path
    }

    private func dimPath(fitted: CGRect, canvas: CGSize) -> Path {
        var path = Path(CGRect(origin: .zero, size: canvas))
        path.addPath(polyPath(fitted: fitted))
        return path
    }

    private func handle(index i: Int, fitted: CGRect) -> some View {
        let p = screenPoint(quad.points[i], in: fitted)
        return ZStack {
            Circle().fill(Color.white)
                .frame(width: 20, height: 20)
                .overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
                .shadow(color: .black.opacity(0.35), radius: 2)
        }
        .frame(width: 46, height: 46)
        .contentShape(Rectangle())
        .position(p)
        .gesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("crop"))
                .onChanged { value in
                    let nx = (value.location.x - fitted.minX) / max(fitted.width, 1)
                    let ny = (value.location.y - fitted.minY) / max(fitted.height, 1)
                    setPoint(i, x: min(max(nx, 0), 1), y: min(max(ny, 0), 1))
                }
        )
    }

    private func setPoint(_ i: Int, x: CGFloat, y: CGFloat) {
        let p = CGPoint(x: x, y: y)
        switch i {
        case 0: quad.tl = p
        case 1: quad.tr = p
        case 2: quad.br = p
        case 3: quad.bl = p
        default: break
        }
        schedulePreview()
    }

    // MARK: - 预览与确认

    private func schedulePreview(source: UIImage? = nil) {
        pendingWork?.cancel()
        guard let src = source ?? base else { return }
        let q = quad
        let text = ratioHint(q)
        let work = DispatchWorkItem {
            let out = CertImage.correct(src, quad: q)
            DispatchQueue.main.async {
                preview = out
                hint = text
            }
        }
        pendingWork = work
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.08, execute: work)
    }

    /// 按四角在图片中的实际边长估算长宽比，与模板差距过大时给提示
    private func ratioHint(_ q: CropQuad) -> String {
        let w = max(image.size.width, 1)
        let h = max(image.size.height, 1)
        func px(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * w, y: p.y * h) }
        func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
            let dx = a.x - b.x, dy = a.y - b.y
            return sqrt(dx * dx + dy * dy)
        }
        let top = dist(px(q.tl), px(q.tr))
        let bottom = dist(px(q.bl), px(q.br))
        let left = dist(px(q.tl), px(q.bl))
        let right = dist(px(q.tr), px(q.br))
        let cw = (top + bottom) / 2
        let ch = (left + right) / 2
        guard cw > 1, ch > 1, expectedRatio > 1 else { return "可拖动四角对准证件边缘" }
        let ratio = max(cw, ch) / min(cw, ch)
        if abs(ratio - expectedRatio) / expectedRatio > 0.3 {
            return "当前四角长宽比与证件模板差距较大，请检查是否框住了整张证件"
        }
        return "长宽比与证件模板吻合，可直接点「完成」"
    }

    private func detect() {
        hint = "正在识别边缘…"
        DispatchQueue.global(qos: .userInitiated).async {
            let q = CertImage.detectQuad(image)
            DispatchQueue.main.async {
                if let q = q {
                    quad = q
                    schedulePreview()
                } else {
                    hint = "未识别到证件边缘，请手动拖动四角"
                }
            }
        }
    }

    private func confirm() {
        let q = quad
        DispatchQueue.global(qos: .userInitiated).async {
            let out = CertImage.correct(image, quad: q) ?? image
            DispatchQueue.main.async {
                onConfirm(out)
            }
        }
    }
}
