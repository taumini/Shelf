import SwiftUI

struct RootView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(model: model)
                .frame(width: 206)
            Divider()
            VStack(spacing: 0) {
                TopBarView(model: model)
                if let error = model.loadError {
                    loadErrorBar(error)
                }
                Divider()
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 880, minHeight: 540)
        .overlay(alignment: .bottom) { banner }
        .sheet(item: $model.editorSession) { vm in
            BookEditorView(vm: vm, app: model)
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.books.isEmpty {
            EmptyStateView(model: model)
        } else if model.filteredBooks.isEmpty {
            NoResultView(model: model)
        } else {
            switch model.viewMode {
            case .list: BookListView(model: model)
            case .grid: BookGridView(model: model)
            }
        }
    }

    /// 读取失败时的醒目提示：坏文件已另存，不能静默显示成空书架
    private func loadErrorBar(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
            Text(text)
                .font(.system(size: 11.5))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button {
                model.loadError = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
            }
            .buttonStyle(.plain)
            .help("关闭提示")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.88))
    }

    @ViewBuilder
    private var banner: some View {
        if let text = model.banner {
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.black.opacity(0.78))
                )
                .padding(.bottom, 20)
                .transition(.opacity)
        }
    }
}

// MARK: - 侧边栏

struct SidebarView: View {
    @ObservedObject var model: AppModel

    private let readingFilters: [ShelfFilter] = [
        .all, .status(.unread), .status(.reading), .status(.finished), .status(.abandoned)
    ]
    private let loanFilters: [ShelfFilter] = [.onLoan, .returned]
    private let otherFilters: [ShelfFilter] = [.reference, .textbook]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "books.vertical.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Color.accentColor)
                Text("Shelf")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    section(readingFilters)
                    sectionSpacer
                    section(loanFilters)
                    sectionSpacer
                    section(otherFilters)
                    if !model.tagFacets.isEmpty {
                        sectionSpacer
                        tagSection
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 8)
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("藏书")
                    Spacer()
                    Text("\(model.books.count) 本")
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 11))

                if model.overdueCount > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "exclamationmark.triangle.fill")
                        Text("\(model.overdueCount) 本逾期未还")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.red)
                } else if model.dueSoonCount > 0 {
                    HStack(spacing: 4) {
                        Image(systemName: "clock.fill")
                        Text("\(model.dueSoonCount) 本三天内到期")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.55))
    }

    private var sectionSpacer: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.07))
            .frame(height: 1)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
    }

    private func section(_ filters: [ShelfFilter]) -> some View {
        ForEach(filters, id: \.self) { f in
            filterRow(f)
        }
    }

    /// 标签栏。用过的标签按书数排序，没有标签时整段不出现。
    private var tagSection: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("标签")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 9)
                .padding(.bottom, 3)
            ForEach(model.tagFacets, id: \.name) { facet in
                filterRow(.tag(facet.name))
            }
        }
    }

    private func filterRow(_ f: ShelfFilter) -> some View {
        let isOn = model.filter == f
        let c = model.count(for: f)
        return Button {
            model.filter = f
        } label: {
            HStack(spacing: 8) {
                Image(systemName: f.symbol)
                    .font(.system(size: 11.5))
                    .frame(width: 15)
                    .foregroundStyle(isOn ? Color.accentColor : Color.secondary)
                Text(f.title)
                    .font(.system(size: 12.5, weight: isOn ? .medium : .regular))
                Spacer(minLength: 4)
                Text("\(c)")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isOn ? Color.accentColor.opacity(0.14) : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 顶部栏

struct TopBarView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            Text(model.filter.title)
                .font(.system(size: 13, weight: .semibold))

            Spacer(minLength: 12)

            searchField

            sortMenu

            Picker("", selection: $model.viewMode) {
                Image(systemName: "list.bullet").tag(ViewMode.list)
                Image(systemName: "square.grid.2x2").tag(ViewMode.grid)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 78)
            .help("切换列表 / 封面墙")

            Button {
                model.createNew()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.accentColor)
                    )
            }
            .buttonStyle(.plain)
            .keyboardShortcut("n", modifiers: .command)
            .help("新增图书 ⌘N")
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
    }

    /// 排序入口：菜单里选维度，再选方向。列表和封面墙共用这一份状态。
    private var sortMenu: some View {
        Menu {
            Picker("排序方式", selection: Binding(
                get: { model.sortKey },
                set: { model.selectSortKey($0) }
            )) {
                ForEach(BookSortKey.allCases) { key in
                    Text(key.title).tag(key)
                }
            }
            .pickerStyle(.inline)

            Divider()

            Button {
                model.sortAscending = true
            } label: {
                if model.sortAscending {
                    Label(model.sortKey.forwardLabel, systemImage: "checkmark")
                } else {
                    Text(model.sortKey.forwardLabel)
                }
            }

            Button {
                model.sortAscending = false
            } label: {
                if model.sortAscending {
                    Text(model.sortKey.reverseLabel)
                } else {
                    Label(model.sortKey.reverseLabel, systemImage: "checkmark")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 9.5))
                Text(model.sortKey.title)
                    .font(.system(size: 11.5))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .opacity(0.55)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("排序方式：\(model.sortKey.title) · \(model.sortAscending ? model.sortKey.forwardLabel : model.sortKey.reverseLabel)")
    }

    private var searchField: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            TextField("搜索书名、作者、出版社、ISBN", text: $model.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
            if !model.searchText.isEmpty {
                Button {
                    model.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .frame(width: 240, height: 26)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }
}

// MARK: - 空状态

struct EmptyStateView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "books.vertical")
                .font(.system(size: 40, weight: .ultraLight))
                .foregroundStyle(Color.primary.opacity(0.2))
            Text("书架是空的")
                .font(.system(size: 14, weight: .medium))
            Text("输入 ISBN 自动抓取书名、作者、出版社和封面\n抓不到就直接手填，ISBN 可以留空")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
            Button {
                model.createNew()
            } label: {
                Text("添加第一本书")
                    .font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.accentColor)
                    )
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }
}

struct NoResultView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 28, weight: .ultraLight))
                .foregroundStyle(Color.primary.opacity(0.2))
            Text(model.searchText.isEmpty ? "这个分类下还没有书" : "没有匹配的书")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }
}
