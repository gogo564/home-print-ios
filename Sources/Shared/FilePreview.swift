import SwiftUI
import PDFKit
import QuickLook
import UIKit
import ImageIO

/// 预览支持的格式分类。Office 只能靠 QuickLook，其余未知格式给占位。
enum FilePreviewKind {
    case pdf
    case image
    case office
    case other

    static func detect(_ url: URL) -> FilePreviewKind {
        switch url.pathExtension.lowercased() {
        case "pdf":
            return .pdf
        case "jpg", "jpeg", "png", "heic", "heif", "gif", "bmp", "tif", "tiff", "webp":
            return .image
        case "doc", "docx", "xls", "xlsx", "ppt", "pptx", "rtf", "txt", "csv", "pages", "numbers", "key":
            return .office
        default:
            return .other
        }
    }

    var icon: String {
        switch self {
        case .pdf: return "doc.richtext"
        case .image: return "photo"
        case .office: return "doc.text"
        case .other: return "doc"
        }
    }
}

enum FileInfo {
    static func sizeText(_ url: URL) -> String {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 else {
            return ""
        }
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
}

/// 缩略图与预览图生成。全部在后台线程调用，失败返回 nil 交给调用方降级成图标。
enum FileThumbnailLoader {

    static func make(url: URL, maxPixel: CGFloat) -> UIImage? {
        switch FilePreviewKind.detect(url) {
        case .pdf:
            return pdfThumbnail(url, maxPixel: maxPixel)
        case .image:
            return downsample(url, maxPixel: maxPixel)
        case .office, .other:
            return nil
        }
    }

    /// 预览用原图，按最大像素降采样，避免分享扩展内存超限被杀
    static func previewImage(url: URL, maxPixel: CGFloat = 2400) -> UIImage? {
        downsample(url, maxPixel: maxPixel)
    }

    private static func pdfThumbnail(_ url: URL, maxPixel: CGFloat) -> UIImage? {
        guard let doc = CGPDFDocument(url as CFURL),
              doc.numberOfPages > 0,
              let page = doc.page(at: 1) else { return nil }
        var box = page.getBoxRect(.cropBox)
        if box.width <= 0 || box.height <= 0 {
            box = page.getBoxRect(.mediaBox)
        }
        guard box.width > 0, box.height > 0 else { return nil }

        let scale = maxPixel / max(box.width, box.height)
        let size = CGSize(width: max(1, (box.width * scale).rounded()),
                          height: max(1, (box.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let c = ctx.cgContext
            c.setFillColor(UIColor.white.cgColor)
            c.fill(CGRect(origin: .zero, size: size))
            c.translateBy(x: 0, y: size.height)
            c.scaleBy(x: scale, y: -scale)
            c.drawPDFPage(page)
        }
    }

    private static func downsample(_ url: URL, maxPixel: CGFloat) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cg)
    }
}

/// 文件缩略图：PDF 渲染首页、图片降采样、Office 与未知格式显示图标
struct FileThumbnailView: View {
    let url: URL
    var size: CGFloat = 56

    @State private var image: UIImage?

    private var kind: FilePreviewKind { FilePreviewKind.detect(url) }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(.secondarySystemBackground))
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(3)
            } else {
                Image(systemName: kind.icon)
                    .font(.system(size: size * 0.38))
                    .foregroundColor(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color(.separator), lineWidth: 0.5)
        )
        .onAppear(perform: loadThumbnail)
    }

    private func loadThumbnail() {
        guard image == nil, kind == .pdf || kind == .image else { return }
        let target = url
        let pixel = size * 3
        DispatchQueue.global(qos: .utility).async {
            let img = FileThumbnailLoader.make(url: target, maxPixel: pixel)
            guard let img = img else { return }
            DispatchQueue.main.async {
                image = img
            }
        }
    }
}

/// 全屏预览页，需放在 NavigationView / NavigationStack 内使用
struct FilePreviewScreen: View {
    let url: URL
    var orientation: String = "portrait"
    var paper: String = "A4"

    @AppStorage("server", store: SharedDefaults.store) private var server = ""
    @AppStorage("username", store: SharedDefaults.store) private var username = ""
    @AppStorage("password", store: SharedDefaults.store) private var password = ""
    @AppStorage("printerURI", store: SharedDefaults.store) private var printerURI = ""

    @State private var image: UIImage?
    @State private var pdfDocument: PDFDocument?
    @State private var finished = false
    @State private var converting = false

    private var kind: FilePreviewKind { FilePreviewKind.detect(url) }

    var body: some View {
        Group {
            switch kind {
            case .pdf:
                if pdfDocument != nil {
                    PDFKitView(document: pdfDocument)
                } else if finished {
                    unavailable
                } else {
                    placeholder
                }
            case .image:
                if let image = image {
                    ScrollView([.horizontal, .vertical]) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding()
                    }
                } else if finished {
                    unavailable
                } else {
                    placeholder
                }
            case .office, .other:
                if let pdfDocument {
                    PDFKitView(document: pdfDocument)
                } else if converting || !finished {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("正在转换预览…")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if QLPreviewController.canPreview(url as NSURL) {
                    QuickLookView(url: url)
                } else {
                    unavailable
                }
            }
        }
        .navigationTitle(url.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
    }

    private func load() {
        guard !finished else { return }
        let target = url
        switch kind {
        case .pdf:
            pdfDocument = PDFDocument(url: target)
            finished = true
        case .image:
            DispatchQueue.global(qos: .userInitiated).async {
                let img = FileThumbnailLoader.previewImage(url: target)
                DispatchQueue.main.async {
                    image = img
                    finished = true
                }
            }
        case .office, .other:
            convertForPreview(target)
        }
    }

    private var hasServer: Bool {
        !server.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    /// 与打印使用同一套服务端转换，预览效果即出纸效果
    private func convertForPreview(_ target: URL) {
        guard hasServer else {
            finished = true
            return
        }
        converting = true
        let cfg = ServerConfig(baseURL: server, username: username, password: password, printerURI: printerURI)
        let ext = target.pathExtension.lowercased()
        let name = target.lastPathComponent
        Task { @MainActor in
            defer {
                converting = false
                finished = true
            }
            guard let data = try? Data(contentsOf: target),
                  let pdf = try? await APIClient.convert(cfg, data: data, filename: name, ext: ext,
                                                         orientation: orientation, paper: paper) else {
                return
            }
            pdfDocument = PDFDocument(data: pdf)
        }
    }

    private var placeholder: some View {
        ProgressView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var unavailable: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.questionmark")
                .font(.system(size: 44))
                .foregroundColor(.secondary)
            Text("该格式无法预览")
                .foregroundColor(.secondary)
            Text("仍可直接打印，不影响出纸")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// QuickLook 容器，用于 docx / xlsx / pptx 等系统可解析的格式
struct QuickLookView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: QLPreviewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL

        init(url: URL) {
            self.url = url
        }

        func numberOfPreviewItems(in controller: QLPreviewController) -> Int {
            1
        }

        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}

/// PDFKit 渲染视图，主 App 与分享扩展共用
struct PDFKitView: UIViewRepresentable {
    let document: PDFDocument?

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = document
        return view
    }

    func updateUIView(_ uiView: PDFView, context: Context) {
        uiView.document = document
    }
}
