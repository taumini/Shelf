import Foundation

/// 极简 HTML 提取工具。不引第三方解析库——豆瓣书页结构稳定，
/// 用几条正则足够，且解析逻辑集中在这里，改版时只改这一个文件。
enum HTMLScraper {

    static func matches(pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let re = try? NSRegularExpression(pattern: pattern,
                                                options: [.dotMatchesLineSeparators, .caseInsensitive]) else {
            return []
        }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length))
    }

    static func firstGroup(pattern: String, in text: String, group: Int = 1) -> String? {
        guard let m = matches(pattern: pattern, in: text).first, m.numberOfRanges > group else { return nil }
        let ns = text as NSString
        let r = m.range(at: group)
        guard r.location != NSNotFound else { return nil }
        return ns.substring(with: r)
    }

    /// 去掉标签，并把换行折叠成空格。
    static func stripTags(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return decodeEntities(s)
    }

    static func decodeEntities(_ s: String) -> String {
        var t = s
        let map = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">",
                   "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&mdash;": "—", "&middot;": "·"]
        for (k, v) in map { t = t.replacingOccurrences(of: k, with: v) }
        return t
    }

    /// 折叠所有空白为单个空格并去首尾
    static func collapse(_ s: String) -> String {
        s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmed
    }
}
