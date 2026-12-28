import SwiftUI

struct BookListView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(model.filteredBooks) { book in
                    BookRowView(model: model, book: book)
                    Rectangle()
                        .fill(Color.primary.opacity(0.06))
                        .frame(height: 1)
                        .padding(.leading, 64)
                }
            }
            .padding(.bottom, 12)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}

struct BookRowView: View {
    @ObservedObject var model: AppModel
    let book: Book

    private var isHovered: Bool { model.hoveredID == book.id }

    var body: some View {
        HStack(spacing: 11) {
            CoverThumb(image: CoverStore.shared.image(for: book.coverID),
                       width: 38, height: 52, cornerRadius: 2.5)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(book.title.isEmpty ? "未命名" : book.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(book.title.isEmpty ? Color.secondary : Color.primary)
                        .lineLimit(1)
                    if let label = book.nonReadingLabel {
                        TagPill(text: label, color: Self.nonReadingColor(book))
                    }
                }
                if !book.authorsText.isEmpty {
                    Text(book.authorsText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                metaLine
                    .font(.system(size: 10.5))
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                // 工具书和教材没有阅读状态，类型标记已经在标题旁边了，这里不重复
                if let status = book.status, !book.isNonReading {
                    TagPill(text: status.rawValue, color: Self.color(for: status))
                }
                if let due = book.dueText {
                    Text(due.text)
                        .font(.system(size: 10.5, weight: due.urgent ? .medium : .regular))
                        .foregroundStyle(due.color)
                } else if !book.source.isEmpty && book.source != "自购" {
                    Text(book.source)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: 92, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .background(isHovered ? Color.primary.opacity(0.045) : Color.clear)
        .onHover { inside in
            if inside {
                model.hoveredID = book.id
            } else if model.hoveredID == book.id {
                model.hoveredID = nil
            }
        }
        .onTapGesture {
            model.edit(book)
        }
        .contextMenu { contextMenu }
    }

    /// 出版社 · 出版日期 · 语言 #标签 拼成一整段文本。
    /// 拼成一段而不是多个 Text 并排放，是为了末尾统一省略：标签再多也不会把这一行挤变形。
    private var metaLine: Text {
        var t = Text(book.publisher.isEmpty ? "未填出版社" : book.publisher)
            .foregroundStyle(Color.secondary)

        func sep() -> Text {
            Text("  ·  ").foregroundStyle(Color.primary.opacity(0.22))
        }

        if !book.publishDate.isEmpty {
            t = t + sep() + Text(book.publishDate).foregroundStyle(Color.secondary)
        }
        // 电子书要能一眼认出来，实体书是绝大多数，不占位
        if book.isEbook {
            t = t + sep() + Text(book.bookFormat).foregroundStyle(Color.teal)
        }
        // 只有「简体中文」一种时不占位；双语书显示成「简体中文 / 英语」
        if let langs = book.languageBadgeText {
            t = t + sep() + Text(langs).foregroundStyle(Color.secondary)
        }
        if !book.tags.isEmpty {
            let joined = book.tags.map { "#\($0)" }.joined(separator: "  ")
            t = t + Text("  ") + Text(joined).foregroundStyle(Color.accentColor.opacity(0.85))
        }
        return t
    }

    @ViewBuilder
    private var contextMenu: some View {
        Button("编辑") { model.edit(book) }

        if !book.isNonReading {
            Menu("阅读状态") {
                ForEach(ReadingStatus.allCases) { s in
                    Button {
                        model.setStatus(s, for: book)
                    } label: {
                        if book.status == s {
                            Label(s.rawValue, systemImage: "checkmark")
                        } else {
                            Text(s.rawValue)
                        }
                    }
                }
            }
        }

        if book.isBorrowed {
            Button(book.isReturned ? "标记未归还" : "标记已归还") {
                model.toggleReturned(book)
            }
        }

        Divider()
        Button("删除", role: .destructive) { model.requestDelete(book) }
    }

    static func color(for status: ReadingStatus) -> Color {
        switch status {
        case .unread: return .secondary
        case .reading: return .blue
        case .finished: return .green
        case .abandoned: return .orange
        }
    }

    /// 工具书紫色、教材青色。不能用靛蓝，那个和「借阅中」的蓝点在封面墙上分不开。
    static func nonReadingColor(_ book: Book) -> Color {
        book.isReference ? .purple : .teal
    }
}

extension Book {
    /// 列表右侧的应还提示
    var dueText: (text: String, color: Color, urgent: Bool)? {
        guard isOnLoan, let days = daysUntilDue else { return nil }
        if days < 0 {
            return ("逾期 \(-days) 天", .red, true)
        } else if days == 0 {
            return ("今天到期", .orange, true)
        } else if days <= 3 {
            return ("还剩 \(days) 天", .orange, true)
        } else {
            let f = DateFormatter()
            f.dateFormat = "M月d日还"
            return (f.string(from: dueDate ?? Date()), .secondary, false)
        }
    }
}
