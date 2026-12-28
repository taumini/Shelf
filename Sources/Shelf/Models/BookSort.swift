import Foundation

/// 书架排序维度。列表和封面墙共用同一份排序状态。
enum BookSortKey: String, CaseIterable, Identifiable {
    case recentAdded
    case title
    case author
    case dueDate
    case clcNumber

    var id: String { rawValue }

    /// 工具栏按钮和菜单里显示的名字
    var title: String {
        switch self {
        case .recentAdded: return "最近录入"
        case .title: return "书名"
        case .author: return "作者"
        case .dueDate: return "应还日期"
        case .clcNumber: return "中图分类号"
        }
    }

    /// 正向（sortAscending = true）的说明
    var forwardLabel: String {
        switch self {
        case .recentAdded: return "最早录入在前"
        case .title, .author, .clcNumber: return "升序 A → Z"
        case .dueDate: return "先到期在前"
        }
    }

    /// 反向（sortAscending = false）的说明
    var reverseLabel: String {
        switch self {
        case .recentAdded: return "最近录入在前"
        case .title, .author, .clcNumber: return "降序 Z → A"
        case .dueDate: return "后到期在前"
        }
    }

    /// 切到某个维度时用哪个方向。最近录入默认新书在上，其余默认正序。
    var defaultAscending: Bool {
        self != .recentAdded
    }
}
