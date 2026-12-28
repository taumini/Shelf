import Foundation

/// 书目查询入口：先查 NeoDB，查不到（notFound）再回退豆瓣。
enum BookInfoFetcher {
    static func fetch(isbn: String) async throws -> FetchedBook {
        do {
            return try await NeodbFetcher.shared.fetch(isbn: isbn)
        } catch FetchError.notFound {
            return try await DoubanFetcher.shared.fetch(isbn: isbn)
        }
    }
}
