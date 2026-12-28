import Foundation
import UserNotifications

/// 还书提醒。用系统本地通知预排未来时间点，app 没开着也能响。
/// 判定条件只有「应还日期非空且未归还」，跟来源字段填什么文字无关。
final class ReminderService {

    static let shared = ReminderService()

    private let center = UNUserNotificationCenter.current()
    private var didRequestAuth = false

    private init() {}

    func bootstrap(books: [Book]) {
        guard !didRequestAuth else { return }
        didRequestAuth = true
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            guard granted else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                self?.reschedule(books: books)
            }
        }
    }

    func reschedule(books: [Book]) {
        center.removeAllPendingNotificationRequests()

        let cal = Calendar.current
        for book in books where book.isOnLoan {
            guard let due = book.dueDate, !book.isReturned else { continue }
            let dueDay = cal.startOfDay(for: due)

            add(at: dueDay, hour: 10, minutesBefore: 1,
                title: "明天要还书", body: dueBody(book, prefix: "明天到期"), id: "due-\(book.id.uuidString)-pre")
            add(at: dueDay, hour: 9, minutesBefore: 0,
                title: "今天该还书了", body: dueBody(book, prefix: "今天到期"), id: "due-\(book.id.uuidString)-day")
        }
    }

    private func dueBody(_ book: Book, prefix: String) -> String {
        let lib = book.borrowLibrary.trimmed
        let name = book.title.trimmed
        return lib.isEmpty ? "《\(name)》\(prefix)" : "《\(name)》\(prefix)，借自 \(lib)"
    }

    private func add(at dueDay: Date, hour: Int, minutesBefore: Int,
                     title: String, body: String, id: String) {
        let cal = Calendar.current
        guard let target = cal.date(byAdding: .day, value: -minutesBefore, to: dueDay),
              let fireDay = cal.date(bySettingHour: hour, minute: 0, second: 0, of: target) else { return }
        guard fireDay > Date() else { return }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fireDay)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)

        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
