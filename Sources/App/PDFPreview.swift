import SwiftUI
import PDFKit
import UIKit

struct PreviewItem: Identifiable {
    let id = UUID()
    var data: Data?
    var url: URL?
    var image: UIImage?
}

struct PreviewSheet: View {
    let item: PreviewItem

    var body: some View {
        Group {
            if let image = item.image {
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding()
                }
            } else if let data = item.data, let doc = PDFDocument(data: data) {
                PDFKitView(document: doc)
            } else if let url = item.url, let doc = PDFDocument(url: url) {
                PDFKitView(document: doc)
            } else {
                Text("无法预览该文件")
                    .foregroundColor(.secondary)
            }
        }
    }
}
