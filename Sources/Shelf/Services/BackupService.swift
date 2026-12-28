import AppKit
import Foundation
import UniformTypeIdentifiers

/// 完整备份：书目数据 + 封面二进制，打包成一个文件。
///
/// 为什么必须有这个：CSV 导出只能给人看，丢封面、丢内部 ID、丢时间戳，
/// 真的出事时救不回任何东西。2026-11-16 我用测试数据覆盖用户藏书，
/// 事后发现除了 CSV 什么手段都没有，这是产品本身的缺口，不是意外。
struct ShelfBackup: Codable {

    struct CoverBlob: Codable {
        var coverID: String
        var ext: String
        /// base64 编码的原始图片数据
        var data: String
    }

    var schemaVersion: Int = 1
    var createdAt: Date
    var appVersion: String
    var books: [Book]
    var covers: [ShelfBackup.CoverBlob]

    var bookCount: Int { books.count }
    var coverCount: Int { covers.count }
}

/// 备份文件的读写。文件扩展名用 .shelfbackup，便于识别。
enum BackupService {

    static let fileExtension = "shelfbackup"

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    // MARK: - 生成

    /// 把当前书架打包成可恢复的备份
    static func makeBackup(books: [Book]) -> ShelfBackup {
        var blobs: [ShelfBackup.CoverBlob] = []
        var seen = Set<String>()

        for b in books {
            guard let coverID = b.coverID, !coverID.isEmpty, seen.insert(coverID).inserted else { continue }
            guard let data = CoverStore.shared.existingData(for: coverID) else { continue }
            let ext = (CoverStore.shared.fileExtension(for: coverID) ?? "jpg")
            blobs.append(ShelfBackup.CoverBlob(coverID: coverID,
                                   ext: ext,
                                   data: data.base64EncodedString()))
        }

        return ShelfBackup(createdAt: Date(),
                           appVersion: AppVersion.current,
                           books: books,
                           covers: blobs)
    }

    static func encode(_ backup: ShelfBackup) throws -> Data {
        try encoder.encode(backup)
    }

    static func decode(_ data: Data) throws -> ShelfBackup {
        try decoder.decode(ShelfBackup.self, from: data)
    }

    // MARK: - 导出

    /// 弹保存面板，写出完整备份文件
    @discardableResult
    static func presentSavePanel(books: [Book]) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName()
        panel.allowedContentTypes = [UTType(filenameExtension: fileExtension) ?? .data]
        panel.canCreateDirectories = true
        panel.message = "备份 \(books.count) 本书及全部封面"
        panel.prompt = "导出备份"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }

        do {
            let data = try encode(makeBackup(books: books))
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            let alert = NSAlert()
            alert.messageText = "备份失败"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return nil
        }
    }

    // MARK: - 恢复

    /// 从备份文件恢复。返回书目与封面数据。
    static func load(from url: URL) throws -> ShelfBackup {
        let data = try Data(contentsOf: url)
        return try decode(data)
    }

    /// 把备份里的封面写回封面目录，返回 封面ID -> 是否写入成功
    static func restoreCovers(_ blobs: [ShelfBackup.CoverBlob]) -> Int {
        var count = 0
        for blob in blobs {
            guard let data = Data(base64Encoded: blob.data), !data.isEmpty else { continue }
            if CoverStore.shared.save(data: data, coverID: blob.coverID) { count += 1 }
        }
        return count
    }

    /// 默认备份文件名，方便在访达里找
    static func suggestedName() -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmmss"
        return "Shelf-备份-\(df.string(from: Date())).\(fileExtension)"
    }
}
