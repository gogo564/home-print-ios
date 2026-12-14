import Foundation
import PDFKit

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
        for number in indices {
            if let p = doc.page(at: number - 1) {
                out.insert(p, at: out.pageCount)
            }
        }
        guard out.pageCount > 0 else { throw APIError.server("PDF 生成失败") }
        guard out.write(to: dst) else { throw APIError.server("PDF 写入失败") }
        return out.pageCount
    }

    /// 页面总数
    static func pageCount(_ url: URL) -> Int {
        PDFDocument(url: url)?.pageCount ?? 0
    }
}
