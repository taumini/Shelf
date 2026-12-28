import AppKit
import Foundation

/// 导出为 CSV。带 UTF-8 BOM，Excel 直接双击就能正确显示中文。
enum ExportService {

    private static let headers = [
        "书名", "作者", "译者", "出版社", "出版日期", "版次", "ISBN", "语言", "标签",
        "中图分类号", "CIP", "来源", "版本", "借出馆", "应还日期", "已归还", "工具书", "教材", "阅读状态", "添加时间"
    ]

    static func csv(from books: [Book]) -> String {
        var lines: [String] = [headers.joined(separator: ",")]

        let df = DateFormatter()
        df.dateFormat = "yyyy.MM.dd"

        for b in books {
            let row = [
                b.title,
                b.authorsText,
                b.translatorsText,
                b.publisher,
                b.publishDate,
                b.edition,
                b.isbn,
                b.languagesText,
                b.tagsText,
                b.clcNumber,
                b.cip,
                b.source,
                b.bookFormat,
                b.borrowLibrary,
                b.dueDate.map { df.string(from: $0) } ?? "",
                b.isReturned ? "是" : "",
                b.isReference ? "是" : "",
                b.isTextbook ? "是" : "",
                b.status?.rawValue ?? "",
                df.string(from: b.createdAt)
            ]
            lines.append(row.map(escape).joined(separator: ","))
        }

        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func escape(_ field: String) -> String {
        let needsQuote = field.contains(",") || field.contains("\"")
            || field.contains("\n") || field.contains("\r")
        guard needsQuote else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// 弹保存面板并写文件，返回是否成功
    @discardableResult
    static func presentSavePanel(books: [Book], suggestedName: String = "Shelf-藏书.csv") -> Bool {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        panel.message = "导出全部 \(books.count) 本书"
        guard panel.runModal() == .OK, let url = panel.url else { return false }

        let content = csv(from: books)
        do {
            try content.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            let alert = NSAlert()
            alert.messageText = "导出失败"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return false
        }
    }
}
