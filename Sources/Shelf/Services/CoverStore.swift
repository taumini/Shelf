import AppKit
import Foundation

/// 封面文件管理。原图原样落盘、不裁不压，只在显示时等比缩放。
final class CoverStore {

    static let shared = CoverStore()

    private let cache = NSCache<NSString, NSImage>()
    private let fm = FileManager.default
    /// coverID -> 文件 URL。目录扫描结果缓存下来，避免每次查封面都扫一遍整个 covers 目录
    private var urlIndex: [String: URL]?

    private init() {
        cache.countLimit = 400
        try? fm.createDirectory(at: LibraryStore.coversDirectory, withIntermediateDirectories: true)
    }

    // MARK: - 路径

    private func refreshIndex() -> [String: URL] {
        var map: [String: URL] = [:]
        let dir = LibraryStore.coversDirectory
        if let names = try? fm.contentsOfDirectory(atPath: dir.path) {
            for name in names where !name.hasPrefix(".") {
                map[(name as NSString).deletingPathExtension] = dir.appendingPathComponent(name)
            }
        }
        urlIndex = map
        return map
    }

    private func fileURL(coverID: String) -> URL? {
        if let hit = urlIndex?[coverID] { return hit }
        // 未命中（或还没建索引）才扫一次目录
        return refreshIndex()[coverID]
    }

    /// 封面文件的扩展名（不含点），备份时需要记下来才能原样还原
    func fileExtension(for coverID: String) -> String? {
        guard let url = fileURL(coverID: coverID) else { return nil }
        return url.pathExtension.isEmpty ? nil : url.pathExtension
    }

    private func extensionFor(_ data: Data) -> String {
        let head = [UInt8](data.prefix(12))
        if head.starts(with: [0xFF, 0xD8, 0xFF]) { return "jpg" }
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "png" }
        if head.starts(with: [0x47, 0x49, 0x46]) { return "gif" }
        if head.count >= 12, Array(head[0..<4]) == [0x52, 0x49, 0x46, 0x46],
           Array(head[8..<12]) == [0x57, 0x45, 0x42, 0x50] { return "webp" }
        return "jpg"
    }

    // MARK: - 读写

    @discardableResult
    func save(data: Data, coverID: String) -> Bool {
        guard !data.isEmpty else { return false }
        let url = LibraryStore.coversDirectory
            .appendingPathComponent(coverID)
            .appendingPathExtension(extensionFor(data))
        do {
            try fm.createDirectory(at: LibraryStore.coversDirectory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            urlIndex?[coverID] = url
            if let img = NSImage(data: data) {
                cache.setObject(img, forKey: coverID as NSString)
            }
            return true
        } catch {
            return false
        }
    }

    func image(for coverID: String?) -> NSImage? {
        guard let coverID, !coverID.isEmpty else { return nil }
        if let hit = cache.object(forKey: coverID as NSString) { return hit }
        guard let url = fileURL(coverID: coverID),
              let data = try? Data(contentsOf: url),
              let img = NSImage(data: data) else { return nil }
        cache.setObject(img, forKey: coverID as NSString)
        return img
    }

    func delete(coverID: String?) {
        guard let coverID, let url = fileURL(coverID: coverID) else { return }
        try? fm.removeItem(at: url)
        urlIndex?.removeValue(forKey: coverID)
        cache.removeObject(forKey: coverID as NSString)
    }

    func existingData(for coverID: String?) -> Data? {
        guard let coverID, let url = fileURL(coverID: coverID) else { return nil }
        return try? Data(contentsOf: url)
    }
}
