import SwiftUI

struct BookGridView: View {
    @ObservedObject var model: AppModel

    private let itemWidth: CGFloat = 146
    private let coverHeight: CGFloat = 204

    var body: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: itemWidth, maximum: itemWidth), spacing: 22)],
                alignment: .leading,
                spacing: 24
            ) {
                ForEach(model.filteredBooks) { book in
                    cell(book)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func cell(_ book: Book) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            CoverThumb(image: CoverStore.shared.image(for: book.coverID),
                       width: itemWidth, height: coverHeight, cornerRadius: 4)
                .overlay(alignment: .topTrailing) {
                    corner(book).padding(6)
                }

            Text(book.title.isEmpty ? "未命名" : book.title)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(height: 31, alignment: .topLeading)
                .foregroundStyle(book.title.isEmpty ? Color.secondary : Color.primary)

            HStack(spacing: 4) {
                Text(book.authorsText.isEmpty ? " " : book.authorsText)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let due = book.dueText {
                    Text(due.urgent ? (book.isOverdue ? "逾期" : "将到期") : "")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(due.color)
                }
            }

            if !book.tags.isEmpty {
                Text(book.tags.map { "#\($0)" }.joined(separator: " "))
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.accentColor.opacity(0.8))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: itemWidth)
        .contentShape(Rectangle())
        .onTapGesture {
            model.edit(book)
        }
        .contextMenu {
            Button("编辑") { model.edit(book) }
            if book.isBorrowed {
                Button(book.isReturned ? "标记未归还" : "标记已归还") {
                    model.toggleReturned(book)
                }
            }
            Divider()
            Button("删除", role: .destructive) { model.requestDelete(book) }
        }
        .help(book.title)
    }

    @ViewBuilder
    private func corner(_ book: Book) -> some View {
        if book.isReference {
            dot(color: .purple)
        } else if book.isTextbook {
            dot(color: .teal)
        } else if book.isOverdue {
            dot(color: .red)
        } else if book.isDueSoon {
            dot(color: .orange)
        } else if book.isOnLoan {
            dot(color: .blue)
        }
    }

    private func dot(color: Color) -> some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.2))
    }
}
