import SwiftUI

struct BookEditorView: View {
    @ObservedObject var vm: BookEditorModel
    @ObservedObject var app: AppModel

    private let sources = ["自购", "借入", "赠书", "交换"]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    isbnSection
                    topSection
                    peopleSection
                    metaSection
                    tagsSection
                    advancedSection
                    holdingSection
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
            }
            Divider()
            footer
        }
        .frame(width: 620, height: 840)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - 头部

    private var header: some View {
        HStack(spacing: 8) {
            Text(vm.isNew ? "新增图书" : "编辑图书")
                .font(.system(size: 14, weight: .semibold))
            if !vm.isNew, let status = vm.draft.status {
                TagPill(text: status.rawValue, color: BookRowView.color(for: status))
            }
            Spacer()
            Text("v\(AppVersion.current)")
                .font(.system(size: 10))
                .foregroundStyle(.quaternary)
        }
        .padding(.horizontal, 22)
        .frame(height: 48)
    }

    // MARK: - ISBN

    private var isbnSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("ISBN，留空就纯手填", text: $vm.isbnQuery)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
                    .frame(maxWidth: 300)
                    .onSubmit { Task { await vm.queryISBN() } }

                Button {
                    Task { await vm.queryISBN() }
                } label: {
                    HStack(spacing: 5) {
                        if vm.isFetching {
                            ProgressView().controlSize(.small).scaleEffect(0.7)
                                .frame(width: 12, height: 12)
                        }
                        Text(vm.isFetching ? "查询中" : "从 NeoDB 查询")
                            .font(.system(size: 12))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!vm.canQuery)

                Spacer()
            }

            if let msg = vm.message {
                HStack(spacing: 8) {
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundStyle(vm.messageIsError ? Color.red : Color.secondary)
                    if let url = vm.sourceURL {
                        Link("在 NeoDB 查看", destination: url)
                            .font(.system(size: 11))
                    }
                }
                .padding(.leading, 2)
            } else {
                Text("10 位或 13 位数字都行。数据来自 NeoDB，抓到的内容只是预填，全部可以改。")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .padding(.leading, 2)
            }
        }
    }

    // MARK: - 封面 + 必填项

    private var topSection: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(spacing: 8) {
                CoverThumb(image: vm.coverImage, width: 108, height: 151, cornerRadius: 4)
                HStack(spacing: 6) {
                    Button("换图") { vm.pickLocalCover() }
                        .font(.system(size: 10.5))
                        .buttonStyle(.link)
                    if vm.coverImage != nil {
                        Button("删除") { vm.removeCover() }
                            .font(.system(size: 10.5))
                            .buttonStyle(.link)
                            .foregroundStyle(.red)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 11) {
                labeledField("书名", required: true) {
                    TextField("必填", text: $vm.draft.title)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                }
                labeledField("出版社", required: true) {
                    HStack(spacing: 6) {
                        TextField("必填", text: $vm.draft.publisher)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5))
                        if vm.draft.publisher.trimmed.isEmpty {
                            Button("未知") {
                                vm.draft.publisher = "未知"
                            }
                            .font(.system(size: 11))
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("查不到出版社的书先填「未知」")
                        }
                    }
                }
            }
            .padding(.top, 2)
        }
    }

    // MARK: - 作者 / 译者

    private var peopleSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            multiValueBlock(
                title: "作者",
                values: $vm.draft.authors,
                placeholder: "作者",
                onAdd: { vm.addAuthor() },
                onRemove: { vm.removeAuthor(at: $0) }
            )
            multiValueBlock(
                title: "译者",
                values: $vm.draft.translators,
                placeholder: "译者",
                onAdd: { vm.addTranslator() },
                onRemove: { vm.removeTranslator(at: $0) }
            )
        }
    }

    private func multiValueBlock(
        title: String,
        values: Binding<[String]>,
        placeholder: String,
        onAdd: @escaping () -> Void,
        onRemove: @escaping (Int) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            ForEach(values.wrappedValue.indices, id: \.self) { i in
                HStack(spacing: 4) {
                    TextField(placeholder, text: Binding(
                        get: { i < values.wrappedValue.count ? values.wrappedValue[i] : "" },
                        set: { newValue in
                            guard i < values.wrappedValue.count else { return }
                            values.wrappedValue[i] = newValue
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))

                    // 按钮区固定宽度，保证每行输入框右边缘对齐
                    HStack(spacing: 4) {
                        if i == values.wrappedValue.count - 1 {
                            smallIconButton("plus") { onAdd() }
                                .help("再加一个\(title)")
                        }
                        if values.wrappedValue.count > 1 {
                            smallIconButton("minus") { onRemove(i) }
                                .help("删掉这一行")
                        }
                    }
                    .frame(width: 44, alignment: .leading)
                }
            }
        }
    }

    // MARK: - 出版信息

    private var metaSection: some View {
        HStack(alignment: .bottom, spacing: 14) {
            labeledField("出版日期", required: false) {
                TextField("如 1985.10", text: $vm.draft.publishDate)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
                    .frame(width: 105)
            }
            labeledField("版次", required: false) {
                TextField("如 第2版", text: $vm.draft.edition)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
                    .frame(width: 100)
            }
            labeledField("ISBN", required: false) {
                TextField("10 或 13 位", text: $vm.draft.isbn)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
                    .frame(width: 132)
            }
            labeledField("语言", required: false) {
                languageMenu
            }
            Spacer()
        }
    }

    /// 语言：点开勾选，双语书勾两个；常用列表里没有的走「自定义语言…」。
    private var languageMenu: some View {
        Menu {
            ForEach(vm.languageChoices, id: \.self) { l in
                Button {
                    vm.toggleLanguage(l)
                } label: {
                    let text = vm.isCustomLanguage(l) ? "\(l)（自定义）" : l
                    if vm.draft.languages.contains(where: {
                        $0.caseInsensitiveCompare(l) == .orderedSame
                    }) {
                        Label(text, systemImage: "checkmark")
                    } else {
                        Text(text)
                    }
                }
            }
            Divider()
            Button("自定义语言…") { vm.promptCustomLanguage() }
        } label: {
            // 指示箭头由菜单样式自己画，这里只放文字，免得出现两个箭头
            Text(vm.draft.languages.isEmpty ? "未设置" : vm.languagesText)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(vm.draft.languages.isEmpty ? Color.secondary : Color.primary)
                .frame(width: 150, alignment: .leading)
        }
        .menuStyle(.button)
        .buttonStyle(.bordered)
        .controlSize(.small)
        .fixedSize()
        .help(vm.draft.languages.isEmpty ? "选择语言，双语书可以多选" : vm.languagesText)
    }

    // MARK: - 标签

    private var tagsSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 4) {
                Text("标签")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                if !vm.draft.tags.isEmpty {
                    Text("\(vm.draft.tags.count) 个")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }

            if !vm.draft.tags.isEmpty {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(vm.draft.tags, id: \.self) { tag in
                        tagChip(tag)
                    }
                }
            }

            HStack(spacing: 6) {
                TextField("回车添加；逗号可一次加多个，顿号算标签内容", text: $vm.tagInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12.5))
                    .onSubmit { vm.commitTag() }

                Button {
                    vm.commitTag()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .semibold))
                        .frame(width: 20, height: 20)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(vm.tagInput.trimmed.isEmpty ? 0.04 : 0.09))
                        )
                }
                .buttonStyle(.plain)
                .disabled(vm.tagInput.trimmed.isEmpty)
                .help("添加标签")

                if !vm.tagSuggestions.isEmpty {
                    Menu {
                        ForEach(vm.tagSuggestions, id: \.self) { t in
                            Button(t) { vm.addKnownTag(t) }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text("已有")
                            Image(systemName: "chevron.down").font(.system(size: 8))
                        }
                        .font(.system(size: 10.5))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("从库里已有的标签里选")
                }
            }
        }
    }

    private func tagChip(_ tag: String) -> some View {
        HStack(spacing: 4) {
            Text(tag)
                .font(.system(size: 11, weight: .medium))
            Button {
                vm.removeTag(tag)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 7, weight: .bold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.secondary.opacity(0.75))
            .help("移除这个标签")
        }
        .foregroundStyle(Color.accentColor)
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .padding(.vertical, 3.5)
        .background(
            Capsule().fill(Color.accentColor.opacity(0.12))
        )
    }

    // MARK: - 高级

    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                vm.showAdvanced.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: vm.showAdvanced ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                    Text("高级信息")
                        .font(.system(size: 11.5, weight: .medium))
                    Text("中图分类号 / CIP，抓不到就空着")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)

            if vm.showAdvanced {
                HStack(spacing: 14) {
                    labeledField("中图分类号", required: false) {
                        TextField("如 I247.5", text: $vm.draft.clcNumber)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5))
                            .frame(width: 130)
                    }
                    labeledField("CIP", required: false) {
                        TextField("如 2010-039167", text: $vm.draft.cip)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5))
                            .frame(width: 150)
                    }
                    Spacer()
                }
                .padding(.top, 10)
            }
        }
    }

    // MARK: - 持有与状态

    private var holdingSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            Divider()

            HStack(alignment: .bottom, spacing: 14) {
                labeledField("来源", required: false) {
                    HStack(spacing: 4) {
                        TextField("如 自购 / 借入", text: $vm.draft.source)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12.5))
                            .frame(width: 108)
                        Menu {
                            ForEach(sources, id: \.self) { s in
                                Button(s) { vm.draft.source = s }
                            }
                        } label: {
                            Image(systemName: "chevron.down").font(.system(size: 9))
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .frame(width: 16)
                    }
                }

                labeledField("版本", required: false) {
                    Picker("", selection: $vm.draft.bookFormat) {
                        ForEach(BookFormat.all, id: \.self) { f in
                            Text(f).tag(f)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .frame(width: 96)
                    .help("实体书还是电子书")
                }

                labeledField("借出馆", required: false) {
                    TextField("借来的书填这里", text: $vm.draft.borrowLibrary)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                        .frame(width: 148)
                }

                labeledField("应还日期", required: false) {
                    HStack(spacing: 6) {
                        if vm.draft.dueDate != nil {
                            DatePicker("", selection: dueBinding, displayedComponents: .date)
                                .labelsHidden()
                                .datePickerStyle(.compact)
                            Button("清除") { vm.draft.dueDate = nil }
                                .font(.system(size: 10.5))
                                .buttonStyle(.link)
                        } else {
                            Button("设置") {
                                vm.draft.dueDate = Calendar.current.date(
                                    byAdding: .day, value: 28, to: Date())
                            }
                            .font(.system(size: 11))
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
                Spacer()
            }

            HStack(spacing: 18) {
                Toggle(isOn: Binding(
                    get: { vm.draft.isReference },
                    set: { vm.setReference($0) }
                )) {
                    Text("工具书").font(.system(size: 12))
                }
                .toggleStyle(.checkbox)
                .help("字典、手册之类不拿来通读的书，勾选后阅读状态不可用")

                Toggle(isOn: Binding(
                    get: { vm.draft.isTextbook },
                    set: { vm.setTextbook($0) }
                )) {
                    Text("教材").font(.system(size: 12))
                }
                .toggleStyle(.checkbox)
                .help("课本、教科书之类，勾选后阅读状态不可用")

                if vm.draft.isBorrowed {
                    Toggle(isOn: $vm.draft.isReturned) {
                        Text("已归还").font(.system(size: 12))
                    }
                    .toggleStyle(.checkbox)
                }
                Spacer()
            }

            HStack(spacing: 8) {
                Text("阅读状态")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(vm.draft.isNonReading
                                     ? Color.secondary.opacity(0.45)
                                     : Color.secondary)
                ForEach(ReadingStatus.allCases) { s in
                    statusButton(s)
                }
                if vm.draft.isNonReading {
                    Text(vm.draft.isReference ? "工具书不参与阅读状态" : "教材不参与阅读状态")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }
            .opacity(vm.draft.isNonReading ? 0.4 : 1)
            .allowsHitTesting(!vm.draft.isNonReading)
        }
    }

    private func statusButton(_ s: ReadingStatus) -> some View {
        let on = vm.draft.status == s
        return Button {
            vm.draft.status = s
        } label: {
            Text(s.rawValue)
                .font(.system(size: 11.5, weight: on ? .medium : .regular))
                .padding(.horizontal, 11)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(on ? BookRowView.color(for: s).opacity(0.16) : Color.primary.opacity(0.05))
                )
                .foregroundStyle(on ? BookRowView.color(for: s) : Color.secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 底部

    private var footer: some View {
        HStack(spacing: 10) {
            if !vm.canSave {
                Label("书名和出版社必填", systemImage: "exclamationmark.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("取消") {
                app.editorSession = nil
            }
            .keyboardShortcut(.escape, modifiers: [])
            .controlSize(.large)

            Button(vm.isNew ? "添加" : "保存") {
                let final = vm.buildFinalBook()
                app.commit(final)
            }
            .keyboardShortcut(.defaultAction)
            .controlSize(.large)
            .disabled(!vm.canSave)
        }
        .padding(.horizontal, 22)
        .frame(height: 58)
    }

    // MARK: - 小工具

    private var dueBinding: Binding<Date> {
        Binding(
            get: { vm.draft.dueDate ?? Date() },
            set: { vm.draft.dueDate = $0 }
        )
    }

    private func labeledField<Content: View>(
        _ title: String,
        required: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 2) {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                if required {
                    Text("*").font(.system(size: 11)).foregroundStyle(.red.opacity(0.7))
                }
            }
            content()
        }
    }

    private func smallIconButton(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 9, weight: .semibold))
                .frame(width: 20, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                )
        }
        .buttonStyle(.plain)
    }
}
