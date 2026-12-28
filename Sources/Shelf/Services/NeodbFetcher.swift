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
        case .notFound: return "NeoDB 上没有这本书的记录，可以直接手填"
        case .blocked: return "NeoDB 暂时限制了请求，稍后再试或直接手填"
        case .network(let m): return "网络错误：\(m)"
        case .parseFailed: return "NeoDB 返回的数据解析失败"
        }
    }
}

/// 限速器：NeoDB 公共实例资源有限，控制频率避免给服务器添负担。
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

/// NeoDB 书目抓取。走公开的 `/api/catalog/search` JSON 接口，无需登录。
/// 数据来自 https://neodb.social，界面会给出条目来源链接。
/// 所有失败都必须能降级成「手填」，主流程不能依赖这里成功。
final class NeodbFetcher {

    static let shared = NeodbFetcher()

    private let session: URLSession
    private let limiter = RateLimiter(interval: 1.2)

    private static let userAgent =
        "Shelf/\(AppVersion.current) (macOS; +https://github.com/taumini/Shelf)"

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 40
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpAdditionalHeaders = [
            "User-Agent": Self.userAgent,
            "Accept": "application/json"
        ]
        session = URLSession(configuration: config)
    }

    // MARK: - 对外入口

    func fetch(isbn raw: String) async throws -> FetchedBook {
        guard let isbn13 = Self.isbn13(from: raw) else { throw FetchError.invalidISBN }

        await limiter.wait()

        var components = URLComponents(string: "https://neodb.social/api/catalog/search")!
        components.queryItems = [
            URLQueryItem(name: "query", value: isbn13),  // 只发 13 位纯数字，带连字符会变模糊搜索
            URLQueryItem(name: "category", value: "book")
        ]
        guard let url = components.url else { throw FetchError.invalidISBN }
        let request = URLRequest(url: url)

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
        case 403, 429: throw FetchError.blocked
        default: throw FetchError.network("HTTP \(http.statusCode)")
        }

        let result: SearchResponse
        do {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            result = try decoder.decode(SearchResponse.self, from: data)
        } catch {
            throw FetchError.parseFailed
        }

        // 没有精确命中时接口会返回模糊匹配的其他书，必须按 ISBN 过滤，宁缺毋滥
        guard let item = result.data.first(where: { Self.isbn13(from: $0.isbn ?? "") == isbn13 }) else {
            throw FetchError.notFound
        }

        var out = FetchedBook()
        if let t = (item.title ?? item.displayTitle)?.trimmed, !t.isEmpty {
            out.title = t
        }
        out.authors = (item.author ?? []).compactMap(Self.cleanPerson)
        out.translators = (item.translator ?? []).compactMap(Self.cleanPerson)
        let house = (item.pubHouse ?? "").trimmed
        if !house.isEmpty {
            out.publisher = house
        } else if let p = item.publisher?.first?.trimmed, !p.isEmpty {
            out.publisher = p
        }
        out.publishDate = Self.publishDate(releaseDate: item.releaseDate,
                                           year: item.pubYear,
                                           month: item.pubMonth)
        if let u = item.url?.trimmed, !u.isEmpty {
            out.detailURL = u.hasPrefix("http") ? u : "https://neodb.social" + u
        } else if let uuid = item.uuid, !uuid.isEmpty {
            out.detailURL = "https://neodb.social/book/\(uuid)"
        }

        if let cover = item.coverImageUrl, let coverURL = URL(string: cover) {
            out.coverData = await downloadCover(coverURL)
        }
        return out
    }

    // MARK: - 解析

    private struct SearchResponse: Decodable {
        let data: [Item]
    }

    private struct Item: Decodable {
        let uuid: String?
        let url: String?
        let title: String?
        let displayTitle: String?
        let author: [String]?
        let translator: [String]?
        let pubHouse: String?
        let publisher: [String]?
        let releaseDate: String?
        let pubYear: Int?
        let pubMonth: Int?
        let isbn: String?
        let coverImageUrl: String?
    }

    /// 清洗单个作者/译者：去掉国籍方括号、角色括号、「著/编/译/续」后缀；空串返回 nil
    static func cleanPerson(_ input: String) -> String? {
        var t = input.trimmed
        t = t.replacingOccurrences(of: "\\[[^\\]]{0,8}\\]", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "［[^］]{0,8}］", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "【[^】]{0,8}】", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "[（(][^）)]{0,40}[）)]", with: "", options: .regularExpression)
        let suffixes = ["编著", "主编", "著", "编", "译", "续", "等", "绘"]
        var changed = true
        while changed {
            changed = false
            t = collapse(t)
            for suffix in suffixes where t.hasSuffix(suffix) {
                t = String(t.dropLast(suffix.count))
                changed = true
            }
        }
        let v = collapse(t)
        return v.isEmpty ? nil : v
    }

    static func collapse(_ s: String) -> String {
        s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// NeoDB 返回 "2008-01"，统一成 "2008.01"；没有日期时退回 年/月 字段
    static func publishDate(releaseDate: String?, year: Int?, month: Int?) -> String? {
        if let raw = releaseDate?.trimmed, !raw.isEmpty {
            let pattern = "^(\\d{4})(?:\\s*[\\-./年]\\s*(\\d{1,2}))?"
            if let re = try? NSRegularExpression(pattern: pattern),
               let m = re.firstMatch(in: raw, range: NSRange(location: 0, length: (raw as NSString).length)) {
                let ns = raw as NSString
                let y = ns.substring(with: m.range(at: 1))
                if m.numberOfRanges > 2, m.range(at: 2).location != NSNotFound {
                    let mo = ns.substring(with: m.range(at: 2))
                    return "\(y).\(mo)"
                }
                return y
            }
        }
        guard let y = year else { return nil }
        if let m = month, (1...12).contains(m) {
            return String(format: "%d.%02d", y, m)
        }
        return String(y)
    }

    /// 把用户输入的 ISBN 归一成 13 位纯数字；10 位自动补 978 前缀并按 ISBN-13 规则算校验位
    static func isbn13(from raw: String) -> String? {
        let s = raw.uppercased().filter { $0.isNumber || $0 == "X" }
        if s.count == 13, s.allSatisfy(\.isNumber) { return s }
        guard s.count == 10 else { return nil }
        let body = "978" + String(s.prefix(9))
        guard body.allSatisfy(\.isNumber) else { return nil }
        var sum = 0
        for (i, ch) in body.enumerated() {
            guard let d = ch.wholeNumberValue else { return nil }
            sum += d * (i.isMultiple(of: 2) ? 1 : 3)
        }
        return body + String((10 - sum % 10) % 10)
    }

    // MARK: - 封面

    private func downloadCover(_ url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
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
