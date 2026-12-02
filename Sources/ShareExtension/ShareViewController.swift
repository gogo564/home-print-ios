import UIKit
import SwiftUI
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {

    private var hosting: UIHostingController<SharePrintView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        SharedInbox.cleanupStale()
        loadFirstAttachment()
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }

    private func show(_ fileURL: URL) {
        let root = SharePrintView(fileURL: fileURL, onClose: { [weak self] in
            self?.finish()
        })
        let host = UIHostingController(rootView: root)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        hosting = host
    }

    private func showError(_ text: String) {
        let alert = UIAlertController(title: "无法读取文件", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "关闭", style: .cancel) { [weak self] _ in
            self?.finish()
        })
        present(alert, animated: true)
    }

    private func loadFirstAttachment() {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
            showError("没有收到内容")
            return
        }
        let providers = items.flatMap { $0.attachments ?? [] }
        guard !providers.isEmpty else {
            showError("没有收到文件")
            return
        }

        if let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) }) {
            loadFile(p, typeIdentifier: UTType.pdf.identifier)
        } else if let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) {
            loadImage(p)
        } else if let p = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.data.identifier) }) {
            loadFile(p, typeIdentifier: UTType.data.identifier)
        } else {
            showError("不支持的内容类型")
        }
    }

    private func loadFile(_ provider: NSItemProvider, typeIdentifier: String) {
        provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { [weak self] url, error in
            guard let self = self else { return }
            guard let src = url else {
                DispatchQueue.main.async {
                    self.showError(error?.localizedDescription ?? "读取失败")
                }
                return
            }
            var name = src.lastPathComponent
            if (name as NSString).pathExtension.isEmpty {
                name += ".bin"
            }
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("share_\(UUID().uuidString.prefix(8))_\(name)")
            do {
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.copyItem(at: src, to: dest)
                DispatchQueue.main.async { self.show(dest) }
            } catch {
                DispatchQueue.main.async { self.showError("复制文件失败") }
            }
        }
    }

    private func loadImage(_ provider: NSItemProvider) {
        provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { [weak self] item, _ in
            var image: UIImage?
            if let img = item as? UIImage {
                image = img
            } else if let url = item as? URL, let data = try? Data(contentsOf: url) {
                image = UIImage(data: data)
            } else if let data = item as? Data {
                image = UIImage(data: data)
            }
            guard let img = image, let jpeg = img.jpegData(compressionQuality: 0.92) else {
                DispatchQueue.main.async { self?.showError("图片读取失败") }
                return
            }
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("share_\(UUID().uuidString.prefix(8)).jpg")
            do {
                try jpeg.write(to: dest)
                DispatchQueue.main.async { self?.show(dest) }
            } catch {
                DispatchQueue.main.async { self?.showError("图片保存失败") }
            }
        }
    }
}
