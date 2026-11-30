import UIKit

/// 身份证正反面合成到同一页（A4/A5），保证输出一页
enum IDCardComposer {

    static func pdf(front: UIImage, back: UIImage, paper: String) -> Data? {
        let isA5 = paper.uppercased() == "A5"
        let pageSize = isA5 ? CGSize(width: 420, height: 595) : CGSize(width: 595, height: 842)
        let cardSize = CGSize(width: 242, height: 153)
        let gap: CGFloat = 28
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize))
        return renderer.pdfData { context in
            context.beginPage()
            let x = (pageSize.width - cardSize.width) / 2
            let totalHeight = cardSize.height * 2 + gap
            let y0 = (pageSize.height - totalHeight) / 2
            draw(front, in: CGRect(x: x, y: y0, width: cardSize.width, height: cardSize.height))
            draw(back, in: CGRect(x: x, y: y0 + cardSize.height + gap, width: cardSize.width, height: cardSize.height))
        }
    }

    private static func draw(_ image: UIImage, in rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.saveGState()
        UIBezierPath(rect: rect).addClip()
        let scale = max(rect.width / image.size.width, rect.height / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2)
        image.draw(in: CGRect(origin: origin, size: size))
        ctx.restoreGState()
    }
}
