import Foundation
import PDFKit

enum PageTools {

    /// 奇数页倒序（用于手动双面第一趟）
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
}
