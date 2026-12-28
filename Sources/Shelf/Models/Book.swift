import Foundation

enum ReadingStatus: String, Codable, CaseIterable, Identifiable {
    case unread = "未读"
    case reading = "在读"
    case finished = "已读"
    case abandoned = "弃读"

    var id: String { rawValue }
}

/// 载体形态。注意：这和「版次」（第2版）是两件事，
/// 指的是这本书是实体书还是电子书。
enum BookFormat {
    static let physical = "实体书"
    static let ebook = "电子书"
    static let all = [physical, ebook]
}

/// 一条图书记录。用户可见字段 18 项。
/// 所有字段都在解码时容错：JSON 里缺字段不会导致整库解码失败，
/// 这样以后加字段不用写迁移代码。
struct Book: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String            // 必填
    var publisher: String        // 必填
    var authors: [String]
    var translators: [String]
    var publishDate: String      // 原样字符串，如 "1985.10" / "2000" / ""
    var isbn: String             // 10 或 13 位原样保留，非必填
    var languages: [String]      // 双语书可以有多个，默认简体中文
    var clcNumber: String        // 中图分类号（高级字段）
    var cip: String              // CIP（高级字段）
    var edition: String          // 版次，如 "1" / "第2版" / "2000年3月第1版"
    var tags: [String]           // 自定义标签，数量不限
    var coverID: String?         // covers/ 下的文件名（不含扩展名）
    var source: String           // 自购 / 借入 / 赠书 / 交换，可自由输入
    var bookFormat: String       // 版本：实体书 / 电子书
    var borrowLibrary: String
    var dueDate: Date?
    var isReturned: Bool
    var isReference: Bool        // 工具书：勾选后阅读状态不可用
    var isTextbook: Bool         // 教材：和工具书一样，勾选后阅读状态不可用
    var status: ReadingStatus?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String = "",
        publisher: String = "",
        authors: [String] = [],
        translators: [String] = [],
        publishDate: String = "",
        isbn: String = "",
        languages: [String] = ["简体中文"],
        clcNumber: String = "",
        cip: String = "",
        edition: String = "",
        tags: [String] = [],
        coverID: String? = nil,
        source: String = "自购",
        bookFormat: String = BookFormat.physical,
        borrowLibrary: String = "",
        dueDate: Date? = nil,
        isReturned: Bool = false,
        isReference: Bool = false,
        isTextbook: Bool = false,
        status: ReadingStatus? = .unread,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.publisher = publisher
        self.authors = authors
        self.translators = translators
        self.publishDate = publishDate
        self.isbn = isbn
        self.languages = languages
        self.clcNumber = clcNumber
        self.cip = cip
        self.edition = edition
        self.tags = tags
        self.coverID = coverID
        self.source = source
        self.bookFormat = bookFormat
        self.borrowLibrary = borrowLibrary
        self.dueDate = dueDate
        self.isReturned = isReturned
        self.isReference = isReference
        self.isTextbook = isTextbook
        self.status = status
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let now = Date()
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        title = (try? c.decode(String.self, forKey: .title)) ?? ""
        publisher = (try? c.decode(String.self, forKey: .publisher)) ?? ""
        authors = (try? c.decode([String].self, forKey: .authors)) ?? []
        translators = (try? c.decode([String].self, forKey: .translators)) ?? []
        publishDate = (try? c.decode(String.self, forKey: .publishDate)) ?? ""
        isbn = (try? c.decode(String.self, forKey: .isbn)) ?? ""
        // 语言：1.4.1 及以前是单个字符串 "language"，现在是数组 "languages"。
        // 旧文件读进来自动转成数组，不写迁移脚本。
        if let arr = try? c.decode([String].self, forKey: .languages) {
            languages = arr
        } else if let legacy = try? decoder.container(keyedBy: LegacyKey.self)
            .decode(String.self, forKey: .language) {
            languages = legacy.trimmed.isEmpty ? [] : [legacy]
        } else {
            languages = ["简体中文"]
        }
        clcNumber = (try? c.decode(String.self, forKey: .clcNumber)) ?? ""
        cip = (try? c.decode(String.self, forKey: .cip)) ?? ""
        edition = (try? c.decode(String.self, forKey: .edition)) ?? ""
        tags = (try? c.decode([String].self, forKey: .tags)) ?? []
        coverID = try? c.decode(String.self, forKey: .coverID)
        source = (try? c.decode(String.self, forKey: .source)) ?? "自购"
        bookFormat = (try? c.decode(String.self, forKey: .bookFormat)) ?? BookFormat.physical
        borrowLibrary = (try? c.decode(String.self, forKey: .borrowLibrary)) ?? ""
        dueDate = try? c.decode(Date.self, forKey: .dueDate)
        isReturned = (try? c.decode(Bool.self, forKey: .isReturned)) ?? false
        isReference = (try? c.decode(Bool.self, forKey: .isReference)) ?? false
        isTextbook = (try? c.decode(Bool.self, forKey: .isTextbook)) ?? false
        status = try? c.decode(ReadingStatus.self, forKey: .status)
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? now
        updatedAt = (try? c.decode(Date.self, forKey: .updatedAt)) ?? now
    }

    // MARK: - 计算属性

    /// 旧版数据里语言字段叫 "language"、值是字符串，只用来读
    private enum LegacyKey: String, CodingKey {
        case language
    }

    var authorsText: String {
        authors.isEmpty ? "" : authors.joined(separator: " / ")
    }

    var translatorsText: String {
        translators.isEmpty ? "" : translators.joined(separator: " / ")
    }

    var tagsText: String {
        tags.joined(separator: " / ")
    }

    /// 语言用 " / " 拼起来，双语书显示成「简体中文 / 英语」
    var languagesText: String {
        languages.joined(separator: " / ")
    }

    /// 列表元信息行要不要显示语言。只有「简体中文」一种时是默认状态，不占位。
    var languageBadgeText: String? {
        if languages.isEmpty { return nil }
        if languages.count == 1 && languages[0] == "简体中文" { return nil }
        return languagesText
    }

    func hasTag(_ tag: String) -> Bool {
        tags.contains { $0.caseInsensitiveCompare(tag) == .orderedSame }
    }

    /// 工具书和教材都不拿来通读，勾了任一个就没有阅读状态。
    /// 所有「要不要显示阅读状态」的判断都必须走这个属性，
    /// 分两处写 isReference || isTextbook 迟早会漏掉一处。
    var isNonReading: Bool {
        isReference || isTextbook
    }

    /// 列表和封面墙上显示的小标记文字
    var nonReadingLabel: String? {
        if isReference { return "工具书" }
        if isTextbook { return "教材" }
        return nil
    }

    var isEbook: Bool {
        bookFormat == BookFormat.ebook
    }

    /// 出版日期里能解析出的年份，只用于排序。
    var publishYear: Int? {
        let digits = publishDate.prefix(while: { $0.isNumber })
        if digits.count == 4 { return Int(digits) }
        // 兼容 "1985.10" 之外偶发的 "1985年" 之类
        let m = publishDate.split(whereSeparator: { !$0.isNumber })
        if let first = m.first, first.count == 4 { return Int(first) }
        return nil
    }

    /// 是否属于借来的书。只要来源含「借」、填了借出馆或应还日期，就认定是。
    var isBorrowed: Bool {
        source.contains("借") || !borrowLibrary.isEmpty || dueDate != nil
    }

    /// 借阅中：借来的、有应还日期、还没还。
    var isOnLoan: Bool {
        isBorrowed && dueDate != nil && !isReturned
    }

    var daysUntilDue: Int? {
        guard let due = dueDate, !isReturned else { return nil }
        let cal = Calendar.current
        let a = cal.startOfDay(for: Date())
        let b = cal.startOfDay(for: due)
        return cal.dateComponents([.day], from: a, to: b).day
    }

    var isOverdue: Bool {
        guard let d = daysUntilDue else { return false }
        return d < 0
    }

    var isDueSoon: Bool {
        guard let d = daysUntilDue else { return false }
        return d >= 0 && d <= 3
    }

    /// 是否缺必填项（用于列表提示，不做拦截式弹窗）
    var isIncomplete: Bool {
        title.trimmed.isEmpty || publisher.trimmed.isEmpty
    }

    var searchText: String {
        ([title, authorsText, translatorsText, publisher, isbn, languagesText, source,
          bookFormat, borrowLibrary, clcNumber, cip, edition, tagsText,
          isTextbook ? "教材" : "",
          isReference ? "工具书" : "",
          status?.rawValue ?? ""]
            .joined(separator: "\n")).lowercased()
    }

    /// 保存前统一清理：去首尾空白、丢掉空的多值项、标签去重、工具书清空阅读状态
    mutating func normalize() {
        title = title.trimmed
        publisher = publisher.trimmed
        authors = authors.map { $0.trimmed }.filter { !$0.isEmpty }
        translators = translators.map { $0.trimmed }.filter { !$0.isEmpty }
        publishDate = publishDate.trimmed
        isbn = isbn.trimmed
        // 语言也是多值，同样的 trim + 大小写不敏感去重
        var seenLanguages: [String] = []
        for l in languages {
            let v = l.trimmed
            guard !v.isEmpty else { continue }
            guard !seenLanguages.contains(where: { $0.caseInsensitiveCompare(v) == .orderedSame }) else { continue }
            seenLanguages.append(v)
        }
        languages = seenLanguages
        clcNumber = clcNumber.trimmed
        cip = cip.trimmed
        edition = edition.trimmed
        // 标签不去重的话，同一个标签在侧边栏会出现两次
        var seen: [String] = []
        for t in tags {
            let v = t.trimmed
            guard !v.isEmpty else { continue }
            guard !seen.contains(where: { $0.caseInsensitiveCompare(v) == .orderedSame }) else { continue }
            seen.append(v)
        }
        tags = seen
        source = source.trimmed
        bookFormat = bookFormat.trimmed.isEmpty ? BookFormat.physical : bookFormat.trimmed
        borrowLibrary = borrowLibrary.trimmed
        if isNonReading { status = nil }
        if status == nil && !isNonReading { status = .unread }
        updatedAt = Date()
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
