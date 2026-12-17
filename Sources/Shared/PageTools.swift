import Foundation
import PDFKit
import CoreGraphics

enum PageTools {

    /// 奇数页倒序（旧接口保留）
    static func oddReversedPDF(_ data: Data) throws -> Data {
        guard let doc = PDFDocument(data: data) else {
            throw APIError.server("PDF 解析失败")
        }
        let count = doc.pageCount
        guard count > 0 else { return data }
        let out = PDFDocument()
        var index = count % 2 == 1 ? count : count - 1
        while index >= 1 {
            if let page = doc.page(at: index - 1) {
                out.insert(page, at: out.pageCount)
            }
            index -= 2
        }
        guard let result = out.dataRepresentation() else {
            throw APIError.server("PDF 生成失败")
        }
        return result
    }

    /// 从 PDF 文件按需抽页写入新文件，避免整份文档常驻内存
    /// - Parameters:
    ///   - odd: true 取奇数页，false 取偶数页
    ///   - descending: 是否倒序（手动双面第二趟需要）
    /// - Returns: 生成文件的页数
    @discardableResult
    static func extract(_ src: URL, to dst: URL, odd: Bool, descending: Bool) throws -> Int {
        guard let doc = PDFDocument(url: src), doc.pageCount > 0 else {
            throw APIError.server("PDF 解析失败")
        }
        let total = doc.pageCount
        var indices: [Int] = []
        var page = odd ? 1 : 2
        while page <= total {
            indices.append(page)
            page += 2
        }
        if descending { indices.reverse() }
        guard !indices.isEmpty else { throw APIError.server("文档没有可打印的页面") }

        let out = PDFDocument()
        // 手动双面：总页数为奇数时，最后一页纸的背面是空白。
        // 第一趟出纸后第一张纸对应最后一页，第二趟必须在最前面留一张空白，
        // 否则整叠背面的奇偶配对会整体错位一页（1 背面空白、9 背面印 8）。
        if !odd && descending && total % 2 == 1,
           let box = doc.page(at: 0)?.bounds(for: .mediaBox),
           let blank = blankPage(size: box.size) {
            out.insert(blank, at: 0)
        }
        for number in indices {
            if let p = doc.page(at: number - 1) {
                out.insert(p, at: out.pageCount)
            }
        }
        guard out.pageCount > 0 else { throw APIError.server("PDF 生成失败") }
        guard out.write(to: dst) else { throw APIError.server("PDF 写入失败") }
        return out.pageCount
    }

    /// 把「奇数页文件 + 偶数页文件（倒序）」还原成原始页序，供记录重打使用
    static func mergeDuplexPair(odd: URL, even: URL, to dst: URL) throws {
        guard let oddDoc = PDFDocument(url: odd), let evenDoc = PDFDocument(url: even) else {
            throw APIError.server("PDF 解析失败")
        }
        let out = PDFDocument()
        for i in 0..<oddDoc.pageCount {
            if let p = oddDoc.page(at: i) {
                out.insert(p, at: out.pageCount)
            }
            let j = evenDoc.pageCount - 1 - i
            if j >= 0, let p = evenDoc.page(at: j) {
                out.insert(p, at: out.pageCount)
            }
        }
        guard out.pageCount > 0, out.write(to: dst) else {
            throw APIError.server("PDF 生成失败")
        }
    }

    /// 页面总数
    static func pageCount(_ url: URL) -> Int {
        PDFDocument(url: url)?.pageCount ?? 0
    }

    /// 生成一张指定尺寸的空白页
    private static func blankPage(size: CGSize) -> PDFPage? {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData) else { return nil }
        var media = CGRect(origin: .zero, size: size)
        guard let ctx = CGContext(consumer: consumer, mediaBox: &media, nil) else { return nil }
        ctx.beginPDFPage(nil)
        ctx.endPDFPage()
        ctx.closePDF()
        return PDFDocument(data: data as Data)?.page(at: 0)
    }
}
