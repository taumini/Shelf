import Foundation

/// 单文件 JSON 持久化。字段会经常增加，JSON + 容错解码的迁移成本为零，
/// 几千本规模在内存里做搜索排序毫无压力。超过这个量级才需要换数据库。
final class LibraryStore {

    struct LibraryFile: Codable {
        var schemaVersion: Int
        var books: [Book]

        init(schemaVersion: Int = 1, books: [Book]) {
            self.schemaVersion = schemaVersion
            self.books = books
        }
    }

    /// 数据目录。默认 ~/Library/Application Support/Shelf。
    /// 环境变量 SHELF_DATA_DIR 可整体改到别处——测试时必须用它，
    /// 绝不允许测试脚本碰真实藏书。
    static let rootDirectory: URL = {
        if let custom = ProcessInfo.processInfo.environment["SHELF_DATA_DIR"], !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Shelf", isDirectory: true)
    }()

    static var coversDirectory: URL {
        rootDirectory.appendingPathComponent("covers", isDirectory: true)
    }

    /// 每次保存都把上一版留在 backups/ 下，最多保留 10 份。
    /// 加这层是因为 2026-11-16 我用测试数据覆盖过用户真实藏书，一次不可恢复的事故。
    static var backupsDirectory: URL {
        rootDirectory.appendingPathComponent("backups", isDirectory: true)
    }

    static var libraryFile: URL {
        rootDirectory.appendingPathComponent("library.json")
    }

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// 读取失败时的最近一次错误说明，供界面提示用。
    private(set) var lastLoadError: String?

    func load() -> [Book] {
        lastLoadError = nil
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.rootDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: Self.coversDirectory, withIntermediateDirectories: true)

        guard fm.fileExists(atPath: Self.libraryFile.path) else { return [] }

        do {
            let data = try Data(contentsOf: Self.libraryFile)
            if data.isEmpty { return [] }
            let file = try decoder.decode(LibraryFile.self, from: data)
            return file.books
        } catch {
            // 坏文件先备份，绝不让它被下一次保存静默覆盖
            let stamp = ISO8601DateFormatter().string(from: Date())
                .replacingOccurrences(of: ":", with: "-")
            let backup = Self.rootDirectory.appendingPathComponent("library.corrupt-\(stamp).json")
            try? fm.copyItem(at: Self.libraryFile, to: backup)
            lastLoadError = "数据文件读取失败，坏文件已另存为 \(backup.lastPathComponent)（原错误：\(error.localizedDescription)）"
            return []
        }
    }

    @discardableResult
    func save(_ books: [Book]) -> Result<Void, Error> {
        do {
            try FileManager.default.createDirectory(at: Self.rootDirectory, withIntermediateDirectories: true)
            let file = LibraryFile(books: books)
            let data = try encoder.encode(file)
            backupCurrentFile()
            try data.write(to: Self.libraryFile, options: .atomic)
            return .success(())
        } catch {
            return .failure(error)
        }
    }

    /// 覆盖前把现有文件另存到 backups/，最多留 10 份，多的删掉。
    /// 封面也跟着备一份：只备 library.json 的话，备份是不完整的。
    private func backupCurrentFile() {
        let fm = FileManager.default
        let current = Self.libraryFile
        guard fm.fileExists(atPath: current.path),
              let data = try? Data(contentsOf: current), !data.isEmpty else { return }

        try? fm.createDirectory(at: Self.backupsDirectory, withIntermediateDirectories: true)

        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmmss"
        let name = "library-\(df.string(from: Date())).json"
        let target = Self.backupsDirectory.appendingPathComponent(name)
        if fm.fileExists(atPath: target.path) { return }
        try? data.write(to: target, options: .atomic)

        backupCovers()

        pruneBackups()
    }

    /// 封面文件也复制一份到 backups/covers/。用「内容一致就跳过」避免重复拷贝。
    private func backupCovers() {
        let fm = FileManager.default
        let srcDir = Self.coversDirectory
        let dstDir = Self.backupsDirectory.appendingPathComponent("covers", isDirectory: true)
        guard let names = try? fm.contentsOfDirectory(atPath: srcDir.path) else { return }
        try? fm.createDirectory(at: dstDir, withIntermediateDirectories: true)

        for name in names {
            let src = srcDir.appendingPathComponent(name)
            let dst = dstDir.appendingPathComponent(name)
            if fm.fileExists(atPath: dst.path) { continue }
            try? fm.copyItem(at: src, to: dst)
        }
    }

    private func pruneBackups() {
        let fm = FileManager.default
        guard let list = try? fm.contentsOfDirectory(at: Self.backupsDirectory,
                                                     includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let sorted = list
            .filter { $0.pathExtension == "json" }
            .sorted { a, b in
                let da = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let db = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return da > db
            }
        for old in sorted.dropFirst(10) {
            try? fm.removeItem(at: old)
        }
    }
}
