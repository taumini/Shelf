import AppKit
import Foundation

struct FetchedBook {
    var title: String?
    var authors: [String] = []
    var translators: [String] = []
    var publisher: String?
    var publishDate: String?
    var edition: String?
    var coverData: Data?
    var detailURL: String?
}

enum FetchError: LocalizedError {
    case invalidISBN
    case notFound
    case blocked
    case network(String)
    case parseFailed

    var errorDescription: String? {
        switch self {
        case .invalidISBN: return "ISBN 位数不对，需要 10 位或 13 位数字"
        case .notFound: return "豆瓣上没有这本书的记录"
        case .blocked: return "豆瓣拦了这次请求，稍后再试或直接手填"
        case .network(let m): return "网络错误：\(m)"
        case .parseFailed: return "页面解析失败，可能豆瓣改版了"
        }
    }
}

/// 限速器：豆瓣是非官方接口，控制频率避免把本机 IP 打进黑名单。
actor RateLimiter {
    private var lastFire = Date.distantPast
    private let interval: TimeInterval

    init(interval: TimeInterval) {
        self.interval = interval
    }

    func wait() async {
        let elapsed = Date().timeIntervalSince(lastFire)
        if elapsed < interval {
            let ns = UInt64((interval - elapsed) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: ns)
        }
        lastFire = Date()
    }
}

/// 豆瓣图书页抓取。没有公开 API，走 /isbn/<isbn>/ 的网页。
/// 所有失败都必须能降级成「手填」，主流程不能依赖这里成功。
final class DoubanFetcher {

    static let shared = DoubanFetcher()

    private let session: URLSession
    private let limiter = RateLimiter(interval: 1.2)

    private static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 40
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = [
            "User-Agent": Self.userAgent,
            "Accept-Language": "zh-CN,zh;q=0.9,en;q=0.8"
        ]
        session = URLSession(configuration: config)
    }

    // MARK: - 对外入口

    func fetch(isbn raw: String) async throws -> FetchedBook {
        let isbn = raw.filter { $0.isNumber }
        guard isbn.count == 10 || isbn.count == 13 else { throw FetchError.invalidISBN }

        await limiter.wait()

        guard let url = URL(string: "https://book.douban.com/isbn/\(isbn)/") else {
            throw FetchError.invalidISBN
        }
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://book.douban.com/", forHTTPHeaderField: "Referer")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw FetchError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else { throw FetchError.network("无响应") }
        switch http.statusCode {
        case 200: break
        case 404: throw FetchError.notFound
        case 403, 418: throw FetchError.blocked
        default: throw FetchError.network("HTTP \(http.statusCode)")
        }
        guard let html = String(data: data, encoding: .utf8) else { throw FetchError.parseFailed }

        // 跳到搜索页说明没有这本书
        if let finalURL = http.url?.absoluteString, finalURL.contains("subject_search") {
            throw FetchError.notFound
        }
        if html.contains("检测到有异常请求") || html.contains("sec.douban.com") {
            throw FetchError.blocked
        }

        var result = try parse(html: html)
        result.detailURL = http.url?.absoluteString

        if let coverURL = parseCoverURL(html: html) {
            result.coverData = await downloadCover(coverURL)
        }
        return result
    }

    // MARK: - 解析

    private func parse(html: String) throws -> FetchedBook {
        var out = FetchedBook()

        if let rawTitle = HTMLScraper.firstGroup(
            pattern: #"<span\s+property="v:itemreviewed">(.*?)</span>"#, in: html) {
            // 副标题会和书名之间带换行，折叠成空格但完整保留
            out.title = HTMLScraper.collapse(HTMLScraper.decodeEntities(
                rawTitle.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)))
        }

        let infoPattern = #"<div\s+id="info"[^>]*>(.*?)</div>"#
        let infoBlock = HTMLScraper.firstGroup(pattern: infoPattern, in: html)
        guard let infoBlock, !infoBlock.isEmpty else {
            if out.title != nil { return out }
            throw FetchError.parseFailed
        }

        let text = HTMLScraper.collapse(HTMLScraper.stripTags(infoBlock))
        let fields = splitFields(text)

        if let rawPublisher = fields["出版社"] {
            let v = rawPublisher.trimmed
            out.publisher = v.isEmpty ? nil : v
        }
        if let rawDate = fields["出版时间"] ?? fields["出版年"] ?? fields["出版日期"] {
            out.publishDate = Self.normalizePublishDate(rawDate)
        }
        if let rawEdition = fields["版次"] {
            let v = rawEdition.trimmed
            out.edition = v.isEmpty ? nil : v
        }
        if let rawAuthors = fields["作者"] {
            out.authors = splitPeople(rawAuthors)
        }
        if let rawTranslators = fields["译者"] {
            out.translators = splitPeople(rawTranslators)
        }

        return out
    }

    /// 把 info 段纯文本按已知字段名切开。
    /// 豆瓣会把多个字段挤在同一行（如「作者 … 译者 …」），所以不能按行处理。
    private func splitFields(_ text: String) -> [String: String] {
        let keys = ["作者", "译者", "绘者", "编者", "校注", "出版社",
                    "出版时间", "出版年", "出版日期", "版次", "ISBN", "页数",
                    "装帧", "定价", "原作名", "副标题", "丛书", "统一书号"]
        let pattern = "(" + keys.joined(separator: "|") + ")\\s*[:：]"
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [:] }

        let ns = text as NSString
        let matches = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var out: [String: String] = [:]
        for (i, m) in matches.enumerated() {
            guard m.numberOfRanges > 1 else { continue }
            let key = ns.substring(with: m.range(at: 1))
            let start = m.range.location + m.range.length
            let end = (i + 1 < matches.count) ? matches[i + 1].range.location : ns.length
            guard end > start else { continue }
            let value = ns.substring(with: NSRange(location: start, length: end - start))
            // 同一字段重复出现时保留第一次（豆瓣偶有重复尾部字段）
            if out[key] == nil { out[key] = value }
        }
        return out
    }

    private func splitPeople(_ raw: String) -> [String] {
        let parts = HTMLScraper.collapse(raw)
            .components(separatedBy: CharacterSet(charactersIn: "/／"))
        var out: [String] = []
        for part in parts {
            // 绘者、插图作者不是文字作者，用户也不需要这个角色，整条丢掉。
            // 简繁两种写法都要覆盖，否则繁体书的「（繪者）」会漏进来。
            let roleMarks = ["繪者", "绘者", "插畫", "插画", "插图", "插圖", "繪圖", "绘图"]
            if roleMarks.contains(where: { part.contains($0) }) { continue }
            let cleaned = Self.cleanPerson(part)
            if !cleaned.isEmpty { out.append(cleaned) }
        }
        return out
    }

    /// 去掉国籍方括号、角色圆括号、「著/编/译」后缀
    static func cleanPerson(_ input: String) -> String {
        var t = input.trimmed
        t = t.replacingOccurrences(of: "\\[[^\\]]{0,8}\\]", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "［[^］]{0,8}］", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "[（(][^）)]{0,10}[）)]", with: "", options: .regularExpression)
        for suffix in ["编著", "主编", "著", "编", "译", "等", "绘"] {
            if t.hasSuffix(suffix) {
                t = String(t.dropLast(suffix.count))
            }
        }
        return HTMLScraper.collapse(t)
    }

    /// 豆瓣返回 "2022-11" / "1997-8" / "2000"，统一成 "2022.11" / "1997.8" / "2000"
    static func normalizePublishDate(_ raw: String) -> String? {
        let s = raw.trimmed
        guard !s.isEmpty else { return nil }
        let pattern = "^(\\d{4})(?:\\s*[\\-./年]\\s*(\\d{1,2}))?"
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) else {
            return s
        }
        let ns = s as NSString
        let year = ns.substring(with: m.range(at: 1))
        if m.numberOfRanges > 2, m.range(at: 2).location != NSNotFound {
            let month = ns.substring(with: m.range(at: 2))
            return "\(year).\(month)"
        }
        return year
    }

    // MARK: - 封面

    private func parseCoverURL(html: String) -> URL? {
        var candidate: String?
        if let block = HTMLScraper.firstGroup(pattern: #"<div\s+id="mainpic"[^>]*>(.*?)</div>"#, in: html) {
            candidate = HTMLScraper.firstGroup(pattern: #"<img[^>]+src="([^"]+)""#, in: block)
        }
        if candidate == nil {
            candidate = HTMLScraper.firstGroup(
                pattern: #"<img[^>]+src="(https://img\d?\.doubanio\.com/view/subject/[^"]+\.jpg)""#,
                in: html)
        }
        guard var s = candidate else { return nil }
        s = s.replacingOccurrences(of: "&amp;", with: "&")
        // 拿大图
        s = s.replacingOccurrences(of: "/view/subject/s/public/", with: "/view/subject/l/public/")
        s = s.replacingOccurrences(of: "/view/subject/m/public/", with: "/view/subject/l/public/")
        return URL(string: s)
    }

    private func downloadCover(_ url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        // 图床强制校验 Referer，缺了直接 418
        request.setValue("https://book.douban.com/", forHTTPHeaderField: "Referer")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  data.count > 1024, NSImage(data: data) != nil else { return nil }
            return data
        } catch {
            return nil
        }
    }
}
