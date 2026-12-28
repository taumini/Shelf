import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum ViewMode: String {
    case list
    case grid
}

enum ShelfFilter: Hashable {
    case all
    case status(ReadingStatus)
    case onLoan
    case returned
    case reference
    case textbook
    case tag(String)

    var title: String {
        switch self {
        case .all: return "全部图书"
        case .status(let s): return s.rawValue
        case .onLoan: return "借阅中"
        case .returned: return "已归还"
        case .reference: return "工具书"
        case .textbook: return "教材"
        case .tag(let t): return t
        }
    }

    var symbol: String {
        switch self {
        case .all: return "books.vertical"
        case .status(.unread): return "circle"
        case .status(.reading): return "book"
        case .status(.finished): return "checkmark.circle"
        case .status(.abandoned): return "xmark.circle"
        case .onLoan: return "building.columns"
        case .returned: return "arrow.uturn.backward.circle"
        case .reference: return "character.book.closed"
        case .textbook: return "graduationcap"
        case .tag: return "number"
        }
    }
}

/// 恢复备份时的两种策略
enum RestoreMode {
    /// 合并：保留现有记录，同 ID 的用备份覆盖
    case merge
    /// 替换：清空后完全还原备份状态
    case replace
}

/// 侧边栏标签栏的一项
struct TagFacet: Hashable {
    let name: String
    let count: Int
}

@MainActor
final class AppModel: ObservableObject {

    static let shared = AppModel()

    @Published var books: [Book] = []
    @Published var filter: ShelfFilter = .all
    @Published var searchText: String = ""

    @Published var sortKey: BookSortKey = AppModel.initialSortState.key {
        didSet { UserDefaults.standard.set(sortKey.rawValue, forKey: "Shelf.sortKey") }
    }

    /// true = 该维度的正向（A→Z、早→晚），false = 反向。
    /// 默认 false，对应「最近录入」的新书在前。
    @Published var sortAscending: Bool = AppModel.initialSortState.ascending {
        didSet { UserDefaults.standard.set(sortAscending, forKey: "Shelf.sortAscending") }
    }

    /// 初始排序。属性初始值不走 didSet，所以调试入口里指定的排序
    /// 不会写进 UserDefaults 污染真实偏好。
    /// 格式：SHELF_DEBUG_SORT=title|author|due|clc|recent  [:asc|:desc]
    private static var initialSortState: (key: BookSortKey, ascending: Bool) {
        if let raw = ProcessInfo.processInfo.environment["SHELF_DEBUG_SORT"], !raw.isEmpty {
            let parts = raw.split(separator: ":").map(String.init)
            let map: [String: BookSortKey] = [
                "recent": .recentAdded,
                "title": .title,
                "author": .author,
                "due": .dueDate,
                "clc": .clcNumber
            ]
            if let key = map[parts[0]] {
                let ascending = parts.count > 1 ? parts[1] == "asc" : key.defaultAscending
                return (key, ascending)
            }
        }
        let saved = UserDefaults.standard.string(forKey: "Shelf.sortKey") ?? ""
        let key = BookSortKey(rawValue: saved) ?? .recentAdded
        if UserDefaults.standard.object(forKey: "Shelf.sortAscending") == nil {
            return (key, key.defaultAscending)
        }
        return (key, UserDefaults.standard.bool(forKey: "Shelf.sortAscending"))
    }

    @Published var viewMode: ViewMode = {
        let raw = UserDefaults.standard.string(forKey: "Shelf.viewMode") ?? "list"
        return ViewMode(rawValue: raw) ?? .list
    }() {
        didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: "Shelf.viewMode") }
    }

    @Published var editorSession: BookEditorModel?
    @Published var hoveredID: UUID?
    @Published var banner: String?
    @Published var loadError: String?

    private let store = LibraryStore()
    private var bannerTask: Task<Void, Never>?

    private init() {
        books = store.load()
        loadError = store.lastLoadError
        // 调试用：直接筛到某个标签，省得每次手动点侧边栏
        if let t = ProcessInfo.processInfo.environment["SHELF_DEBUG_TAG"], !t.isEmpty {
            filter = .tag(t)
        }
        ReminderService.shared.bootstrap(books: books)
    }

    // MARK: - 筛选与统计

    var filteredBooks: [Book] {
        var list = books

        let q = searchText.trimmed.lowercased()
        if !q.isEmpty {
            list = list.filter { $0.searchText.contains(q) }
        }

        list = list.filter { matches($0, filter: filter) }

        return list.sorted(by: comesBefore)
    }

    /// 筛选条件与计数共用的判定，避免两处各写一遍改漏。
    private func matches(_ book: Book, filter f: ShelfFilter) -> Bool {
        switch f {
        case .all:
            // 「全部图书」就是全部：工具书和教材也算藏书。
            // 它们不会污染阅读状态列表——勾了工具书/教材的书 status 是 nil，
            // .status 按 status 比对，天然把它们排除了。
            return true
        case .status(let s):
            return book.status == s && !book.isNonReading
        case .onLoan:
            return book.isOnLoan
        case .returned:
            return book.isBorrowed && book.isReturned
        case .reference:
            return book.isReference
        case .textbook:
            return book.isTextbook
        case .tag(let t):
            // 点标签是你主动要看的，工具书和教材也一起显示
            return book.hasTag(t)
        }
    }

    /// 切换排序维度时，方向回到该维度的默认值。
    /// 不这么做的话，从「书名 A→Z」切到「最近录入」会变成最早的在前，处处反直觉。
    func selectSortKey(_ key: BookSortKey) {
        guard key != sortKey else { return }
        sortKey = key
        sortAscending = key.defaultAscending
    }

    /// 排序主逻辑。空值（没作者 / 没填分类号 / 不是借阅中的书）
    /// 无论升序降序都沉底，所以不能简单地整体反转数组。
    private func comesBefore(_ a: Book, _ b: Book) -> Bool {
        switch sortKey {
        case .recentAdded:
            if a.createdAt != b.createdAt {
                return sortAscending ? a.createdAt < b.createdAt : a.createdAt > b.createdAt
            }
            return tieBreak(a, b)

        case .dueDate:
            // 只有借阅中的书有「应还」这件事，已归还和自有书一起沉底
            return compareOptional(a.isOnLoan ? a.dueDate : nil,
                                   b.isOnLoan ? b.dueDate : nil,
                                   lessThan: { $0 < $1 },
                                   a: a, b: b)

        case .title:
            return compareOptional(a.title.isEmpty ? nil : a.title,
                                   b.title.isEmpty ? nil : b.title,
                                   lessThan: Self.localizedBefore,
                                   a: a, b: b)

        case .author:
            return compareOptional(a.authorsText.isEmpty ? nil : a.authorsText,
                                   b.authorsText.isEmpty ? nil : b.authorsText,
                                   lessThan: Self.localizedBefore,
                                   a: a, b: b)

        case .clcNumber:
            return compareOptional(a.clcNumber.isEmpty ? nil : a.clcNumber,
                                   b.clcNumber.isEmpty ? nil : b.clcNumber,
                                   lessThan: Self.localizedBefore,
                                   a: a, b: b)
        }
    }

    /// 两个可选排序值比较：都有值按方向比，一方为空则空的一方永远在后。
    private func compareOptional<T>(_ av: T?, _ bv: T?,
                                    lessThan: (T, T) -> Bool,
                                    a: Book, b: Book) -> Bool {
        switch (av, bv) {
        case let (x?, y?):
            if lessThan(x, y) { return sortAscending }
            if lessThan(y, x) { return !sortAscending }
            return tieBreak(a, b)
        case (nil, nil):
            return tieBreak(a, b)
        case (nil, _):
            return false
        case (_, nil):
            return true
        }
    }

    /// 主键相同时的兜底：先按书名拼音（同分类号 / 同作者的书按书名排成一排更好找），
    /// 书名也一样才看录入时间和 id——Swift 的 sort 不稳定，没有最终兜底顺序会抖动。
    private func tieBreak(_ a: Book, _ b: Book) -> Bool {
        switch (a.title.isEmpty ? nil : a.title, b.title.isEmpty ? nil : b.title) {
        case let (x?, y?):
            let r = x.localizedStandardCompare(y)
            if r != .orderedSame { return r == .orderedAscending }
        case (.none, .some):
            return false          // 没有书名的排后面
        case (.some, .none):
            return true
        case (.none, .none):
            break
        }
        if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
        return a.id.uuidString < b.id.uuidString
    }

    /// Finder 同款比较：中文按拼音、数字按数值（第2版排在第10版前面）、忽略大小写。
    private static func localizedBefore(_ a: String, _ b: String) -> Bool {
        a.localizedStandardCompare(b) == .orderedAscending
    }

    func count(for f: ShelfFilter) -> Int {
        books.filter { matches($0, filter: f) }.count
    }

    /// 侧边栏标签栏：按用了多少本书排，多的在上面
    var tagFacets: [TagFacet] {
        // key 用小写做去重（Tag / tag 算同一个），展示名保留第一次写入的写法
        var displayName: [String: String] = [:]
        var counts: [String: Int] = [:]

        for b in books {
            for t in b.tags {
                let key = t.lowercased()
                if displayName[key] == nil { displayName[key] = t }
                counts[key, default: 0] += 1
            }
        }

        var list: [TagFacet] = []
        for (key, n) in counts {
            list.append(TagFacet(name: displayName[key] ?? key, count: n))
        }
        list.sort { a, b in
            if a.count != b.count { return a.count > b.count }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }

        // 当前选中的标签如果一本书都不剩了（刚把最后一本的标签删掉），
        // 仍然留一行，否则侧边栏高亮消失、内容区空着，看着像 bug
        if case .tag(let t) = filter {
            let exists = list.contains { $0.name.caseInsensitiveCompare(t) == .orderedSame }
            if !exists {
                list.insert(TagFacet(name: t, count: 0), at: 0)
            }
        }
        return list
    }

    /// 库里的全部标签名，编辑表单的「从已有标签选」用
    var allTagNames: [String] {
        tagFacets.map { $0.name }
    }

    var overdueCount: Int {
        books.filter { $0.isOverdue }.count
    }

    var dueSoonCount: Int {
        books.filter { $0.isDueSoon }.count
    }

    // MARK: - 增删改

    func createNew() {
        editorSession = BookEditorModel(book: Book(), isNew: true, knownTags: allTagNames)
    }

    func edit(_ book: Book) {
        editorSession = BookEditorModel(book: book, isNew: false, knownTags: allTagNames)
    }

    func commit(_ book: Book) {
        var b = book
        b.normalize()
        guard !b.isIncomplete else {
            showBanner("书名和出版社必须填写")
            return
        }

        if let idx = books.firstIndex(where: { $0.id == b.id }) {
            // 封面被替换时删掉旧文件
            let old = books[idx].coverID
            if let old, old != b.coverID {
                CoverStore.shared.delete(coverID: old)
            }
            books[idx] = b
        } else {
            books.append(b)
        }

        persist()
        editorSession = nil
        ReminderService.shared.reschedule(books: books)
    }

    func requestDelete(_ book: Book) {
        let alert = NSAlert()
        alert.messageText = "删除《\(book.title)》？"
        alert.informativeText = "记录和封面会一起删掉，不能撤销。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            delete(book)
        }
    }

    func delete(_ book: Book) {
        CoverStore.shared.delete(coverID: book.coverID)
        books.removeAll { $0.id == book.id }
        persist()
        showBanner("已删除《\(book.title)》")
        ReminderService.shared.reschedule(books: books)
    }

    func toggleReturned(_ book: Book) {
        guard let idx = books.firstIndex(where: { $0.id == book.id }) else { return }
        books[idx].isReturned.toggle()
        books[idx].updatedAt = Date()
        persist()
        ReminderService.shared.reschedule(books: books)
    }

    func setStatus(_ status: ReadingStatus, for book: Book) {
        guard let idx = books.firstIndex(where: { $0.id == book.id }) else { return }
        guard !books[idx].isNonReading else { return }
        books[idx].status = status
        books[idx].updatedAt = Date()
        persist()
    }

    // MARK: - 持久化

    private func persist() {
        let result = store.save(books)
        if case .failure(let err) = result {
            showBanner("保存失败：\(err.localizedDescription)")
        }
    }

    // MARK: - 备份与恢复

    /// 导出完整备份（含封面）
    func exportBackup() {
        if books.isEmpty {
            showBanner("书架还是空的，没有可备份的内容")
            return
        }
        if let url = BackupService.presentSavePanel(books: books) {
            showBanner("已备份 \(books.count) 本到 \(url.lastPathComponent)")
        }
    }

    /// 把备份里的书目放回书架。mode 决定合并还是整体替换。
    /// UI 的恢复流程和调试入口都走这里，保证测到的是同一条代码路径。
    func restoreBackupBooks(_ incoming: [Book], mode: RestoreMode) {
        switch mode {
        case .replace:
            books = incoming
        case .merge:
            // 按 id 合并：备份里有的覆盖现有的，其余保留
            var merged = books
            for b in incoming {
                if let idx = merged.firstIndex(where: { $0.id == b.id }) {
                    merged[idx] = b
                } else {
                    merged.append(b)
                }
            }
            books = merged
        }
        persist()
        ReminderService.shared.reschedule(books: books)
    }

    /// 从备份文件恢复。mode 决定是合并还是整体替换。
    func restoreBackup(from url: URL, mode: RestoreMode) {
        do {
            let backup = try BackupService.load(from: url)
            let coverCount = BackupService.restoreCovers(backup.covers)
            restoreBackupBooks(backup.books, mode: mode)
            showBanner("已恢复 \(backup.bookCount) 本、\(coverCount) 张封面")
        } catch {
            let alert = NSAlert()
            alert.messageText = "恢复失败"
            alert.informativeText = """
            这个文件可能不是 Shelf 备份，或者已经损坏。

            \(error.localizedDescription)
            """
            alert.runModal()
        }
    }

    /// 弹面板选备份文件，问用户合并还是替换
    func promptRestoreBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: BackupService.fileExtension) ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "选择一个 Shelf 备份文件"
        panel.prompt = "恢复"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let alert = NSAlert()
        alert.messageText = "如何恢复这份备份？"
        alert.informativeText = """
        备份里的书会按下面的方式放回书架。

        「合并」：书架上已有的书保留，备份里同 ID 的会覆盖，新书追加。
        「替换」：清空当前书架，完全还原备份时的状态。

        当前书架上有 \(books.count) 本书。
        """
        alert.addButton(withTitle: "合并")
        alert.addButton(withTitle: "替换全部")
        alert.addButton(withTitle: "取消")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            restoreBackup(from: url, mode: .merge)
        case .alertSecondButtonReturn:
            restoreBackup(from: url, mode: .replace)
        default:
            break
        }
    }

    func showBanner(_ text: String) {
        banner = text
        bannerTask?.cancel()
        bannerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.banner = nil }
        }
    }
}
