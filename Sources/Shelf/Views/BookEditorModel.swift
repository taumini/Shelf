import AppKit
import Foundation

/// 编辑会话的草稿状态。抓取结果只往空字段里填，绝不覆盖你已经敲进去的内容。
@MainActor
final class BookEditorModel: ObservableObject, Identifiable {

    let id = UUID()
    let isNew: Bool

    @Published var draft: Book
    @Published var isbnQuery: String
    @Published var isFetching = false
    @Published var message: String?
    @Published var messageIsError = false
    @Published var sourceURL: URL?
    @Published var showAdvanced = false
    @Published var tagInput = ""

    /// 库里已经用过的标签，用于「从已有标签选」和输入联想
    let knownTags: [String]

    /// 待落盘的新封面数据（来自抓取或本地选图）
    @Published var pendingCoverData: Data?
    @Published var coverImage: NSImage?
    @Published var coverRemoved = false

    init(book: Book, isNew: Bool, knownTags: [String] = []) {
        var b = book
        // 多值字段至少留一个空行，否则 UI 上连输入框都没有
        if b.authors.isEmpty { b.authors = [""] }
        if b.translators.isEmpty { b.translators = [""] }
        self.draft = b
        self.isNew = isNew
        self.knownTags = knownTags
        self.isbnQuery = book.isbn
        self.coverImage = CoverStore.shared.image(for: book.coverID)
        // 调试用：直接展开高级信息，方便截图核对
        self.showAdvanced = ProcessInfo.processInfo.environment["SHELF_DEBUG_ADVANCED"] == "1"
    }

    // MARK: - 抓取

    var canQuery: Bool {
        let cleaned = isbnQuery.uppercased().filter { $0.isNumber || $0 == "X" }
        return (cleaned.count == 10 || cleaned.count == 13) && !isFetching
    }

    func queryISBN() async {
        guard canQuery else {
            message = "ISBN 需要 10 位或 13 位数字"
            messageIsError = true
            return
        }

        isFetching = true
        message = nil
        sourceURL = nil

        do {
            let fetched = try await NeodbFetcher.shared.fetch(isbn: isbnQuery)
            let filled = apply(fetched)
            if filled.isEmpty {
                message = "抓到了数据，但表单里这些字段都已有内容，没有覆盖"
            } else {
                message = "已补全：\(filled.joined(separator: "、"))，都可以再改"
            }
            messageIsError = false
            sourceURL = fetched.detailURL.flatMap(URL.init(string:))
            // ISBN 保持你输入的原样，不用 NeoDB 回传的 13 位
            if draft.isbn.trimmed.isEmpty {
                draft.isbn = isbnQuery.uppercased().filter { $0.isNumber || $0 == "X" }
            }
        } catch {
            message = error.localizedDescription
            messageIsError = true
        }

        isFetching = false
    }

    /// 只填空字段，返回实际填了哪些。用户已填的一律不动。
    private func apply(_ f: FetchedBook) -> [String] {
        var filled: [String] = []

        if draft.title.trimmed.isEmpty, let t = f.title, !t.isEmpty {
            draft.title = t
            filled.append("书名")
        }
        if draft.authors.allSatisfy({ $0.trimmed.isEmpty }), !f.authors.isEmpty {
            draft.authors = f.authors
            filled.append("作者")
        }
        if draft.translators.allSatisfy({ $0.trimmed.isEmpty }), !f.translators.isEmpty {
            draft.translators = f.translators
            filled.append("译者")
        }
        if draft.publisher.trimmed.isEmpty, let p = f.publisher, !p.isEmpty {
            draft.publisher = p
            filled.append("出版社")
        }
        if draft.publishDate.trimmed.isEmpty, let d = f.publishDate, !d.isEmpty {
            draft.publishDate = d
            filled.append("出版日期")
        }
        if draft.edition.trimmed.isEmpty, let e = f.edition, !e.isEmpty {
            draft.edition = e
            filled.append("版次")
        }
        if coverImage == nil, let data = f.coverData, let img = NSImage(data: data) {
            pendingCoverData = data
            coverImage = img
            coverRemoved = false
            filled.append("封面")
        }
        return filled
    }

    // MARK: - 封面

    func pickLocalCover() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.message = "选择封面图片"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), let img = NSImage(data: data) else {
            message = "这个文件读不出图片"
            messageIsError = true
            return
        }
        pendingCoverData = data
        coverImage = img
        coverRemoved = false
    }

    func removeCover() {
        pendingCoverData = nil
        coverImage = nil
        coverRemoved = true
    }

    // MARK: - 多值字段

    func addAuthor() { draft.authors.append("") }
    func removeAuthor(at index: Int) {
        guard draft.authors.indices.contains(index) else { return }
        draft.authors.remove(at: index)
    }
    func addTranslator() { draft.translators.append("") }
    func removeTranslator(at index: Int) {
        guard draft.translators.indices.contains(index) else { return }
        draft.translators.remove(at: index)
    }

    // MARK: - 语言（多值）

    /// 下拉里给的常用语言，双语书勾两个就行；别的可以用「自定义语言…」
    static let languageOptions = ["简体中文", "繁体中文", "英语", "日语", "韩语",
                                  "法语", "德语", "俄语", "西班牙语"]

    /// 菜单里实际列出来的语言 = 常用语言 + 本书已经选上的自定义语言。
    /// 自定义的也必须出现在菜单里，否则勾上去就再没有地方取消它了。
    var languageChoices: [String] {
        var list = Self.languageOptions
        for l in draft.languages where !list.contains(where: {
            $0.caseInsensitiveCompare(l) == .orderedSame
        }) {
            list.append(l)
        }
        return list
    }

    /// 不是常用语言 → 菜单里加「（自定义）」后缀，方便认出来
    func isCustomLanguage(_ language: String) -> Bool {
        !Self.languageOptions.contains { $0.caseInsensitiveCompare(language) == .orderedSame }
    }

    /// 下拉按钮上显示的文字
    var languagesText: String {
        draft.languages.joined(separator: " / ")
    }

    func toggleLanguage(_ language: String) {
        if let i = draft.languages.firstIndex(where: {
            $0.caseInsensitiveCompare(language) == .orderedSame
        }) {
            draft.languages.remove(at: i)
        } else {
            draft.languages.append(language)
        }
    }

    /// 常用列表里没有的语言，弹个输入框加进去
    func promptCustomLanguage() {
        let alert = NSAlert()
        alert.messageText = "添加语言"
        alert.informativeText = "双语书可以再加一种，用 / 分隔显示。"
        alert.addButton(withTitle: "添加")
        alert.addButton(withTitle: "取消")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.placeholderString = "如 意大利语"
        field.stringValue = ""
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let v = field.stringValue.trimmed
        guard !v.isEmpty else { return }
        guard !draft.languages.contains(where: {
            $0.caseInsensitiveCompare(v) == .orderedSame
        }) else { return }
        draft.languages.append(v)
    }

    /// 工具书 / 教材勾选联动：勾上任一个就清空阅读状态，两个都取消才回到未读。
    func setReference(_ on: Bool) {
        draft.isReference = on
        syncReadingAvailability()
    }

    func setTextbook(_ on: Bool) {
        draft.isTextbook = on
        syncReadingAvailability()
    }

    /// 两个勾选框共用的收尾逻辑。单独判断 isReference 会漏掉教材。
    private func syncReadingAvailability() {
        if draft.isNonReading {
            draft.status = nil
        } else if draft.status == nil {
            draft.status = .unread
        }
    }

    // MARK: - 标签

    /// 已有但没有加在这本书上的标签，给下拉菜单用
    var tagSuggestions: [String] {
        let current = Set(draft.tags.map { $0.lowercased() })
        return knownTags.filter { !current.contains($0.lowercased()) }
    }

    /// 回车或点加号时提交输入框里的内容。
    /// 用逗号或分号隔开的多个标签一次就能加进去，不用一个一个敲。
    /// 顿号「、」**不是**分隔符——「英、美」这种本身就是一个标签。
    func commitTag(_ raw: String? = nil) {
        let source = raw ?? tagInput
        let parts = source.components(separatedBy: CharacterSet(charactersIn: ",，;；"))
        for p in parts {
            let v = p.trimmed
            guard !v.isEmpty else { continue }
            guard !draft.hasTag(v) else { continue }
            draft.tags.append(v)
        }
        tagInput = ""
    }

    func addKnownTag(_ tag: String) {
        guard !draft.hasTag(tag) else { return }
        draft.tags.append(tag)
    }

    func removeTag(_ tag: String) {
        draft.tags.removeAll { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    // MARK: - 保存

    var canSave: Bool {
        !draft.title.trimmed.isEmpty && !draft.publisher.trimmed.isEmpty
    }

    /// 把待保存的封面落地，返回最终要写入的记录
    func buildFinalBook() -> Book {
        // 输入框里还没按回车的标签一起存进去，免得白敲一遍
        commitTag()
        var b = draft

        if let data = pendingCoverData {
            let newID = UUID().uuidString
            if CoverStore.shared.save(data: data, coverID: newID) {
                // 新图落盘成功后再删旧图；失败时旧图保留，封面不会丢
                if let old = draft.coverID { CoverStore.shared.delete(coverID: old) }
                b.coverID = newID
            } else {
                b.coverID = draft.coverID
            }
        } else if coverRemoved {
            if let old = draft.coverID { CoverStore.shared.delete(coverID: old) }
            b.coverID = nil
        }

        if b.isNonReading { b.status = nil }
        return b
    }
}
