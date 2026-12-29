import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

    private var window: NSWindow?
    private var settingsWindow: NSWindow?
    private var updateWindow: NSWindow?
    private let model = AppModel.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMenu()
        makeWindow()
        openDebugEditorIfNeeded()

        Updater.shared.onUpdateFound = { [weak self] info in self?.showUpdatePrompt(info) }
        let env = ProcessInfo.processInfo.environment
        // 调试入口会很快退出或自己开窗，不参与自动检查
        let isDebugRun = env.keys.contains { $0.hasPrefix("SHELF_DEBUG_") }
        if !isDebugRun {
            // Shelf 不常驻：启动 3 秒后检查一次就够了，不做定时轮询
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                Task { @MainActor in Updater.shared.autoCheckOnLaunch() }
            }
        }
        if env["SHELF_DEBUG_SETTINGS"] == "1" || CommandLine.arguments.contains("--settings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.openSettings()
            }
        }
    }

    /// 调试用：用环境变量直接打开编辑器，方便截图验证界面
    private func openDebugEditorIfNeeded() {
        let env = ProcessInfo.processInfo.environment

        // 备份 / 恢复的无 UI 入口，供端到端测试脚本调用。
        // 必须走 app 自己的 BackupService，测试的才是产品代码。
        if let path = env["SHELF_DEBUG_BACKUP"], !path.isEmpty {
            let backup = BackupService.makeBackup(books: model.books)
            do {
                let data = try BackupService.encode(backup)
                try data.write(to: URL(fileURLWithPath: path), options: .atomic)
                print("BACKUP_OK books=\(backup.bookCount) covers=\(backup.coverCount) bytes=\(data.count)")
            } catch {
                print("BACKUP_ERROR \(error.localizedDescription)")
            }
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }

        if let spec = env["SHELF_DEBUG_RESTORE"], !spec.isEmpty {
            // 格式 "<路径>|merge" 或 "<路径>|replace"，走的是和菜单完全一样的恢复路径
            let parts = spec.split(separator: "|", maxSplits: 1).map(String.init)
            let path = parts[0]
            let mode: RestoreMode = parts.count > 1 && parts[1] == "merge" ? .merge : .replace
            do {
                let backup = try BackupService.load(from: URL(fileURLWithPath: path))
                let covers = BackupService.restoreCovers(backup.covers)
                model.restoreBackupBooks(backup.books, mode: mode)
                print("RESTORE_OK mode=\(mode == .merge ? "merge" : "replace") books=\(backup.bookCount) covers=\(covers)")
            } catch {
                print("RESTORE_ERROR \(error.localizedDescription)")
            }
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }

        if env["SHELF_DEBUG_RESAVE"] != nil {
            // 触发一次保存，用来验证自动备份是否落盘
            model.restoreBackupBooks(model.books, mode: .replace)
            print("RESAVE_OK books=\(model.books.count)")
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }

        if env["SHELF_DEBUG_EXPORT"] != nil {
            print(ExportService.csv(from: model.books))
            fflush(stdout)
            NSApp.terminate(nil)
            return
        }

        if let isbn = env["SHELF_DEBUG_FETCH"] {
            Task {
                print("== fetch \(isbn)")
                do {
                    let r = try await BookInfoFetcher.fetch(isbn: isbn)
                    print("title:      \(r.title ?? "-")")
                    print("authors:    \(r.authors)")
                    print("translators:\(r.translators)")
                    print("publisher:  \(r.publisher ?? "-")")
                    print("date:       \(r.publishDate ?? "-")")
                    print("coverBytes: \(r.coverData?.count ?? 0)")
                    print("detailURL:  \(r.detailURL ?? "-")")
                } catch {
                    print("ERROR: \(error.localizedDescription)")
                }
                fflush(stdout)
                NSApp.terminate(nil)
            }
            return
        }

        guard let mode = env["SHELF_DEBUG_EDITOR"] else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self else { return }
            switch mode {
            case "first":
                if let b = self.model.books.first { self.model.edit(b) }
            case "ref":
                if let b = self.model.books.first(where: { $0.isReference }) { self.model.edit(b) }
            case "textbook":
                if let b = self.model.books.first(where: { $0.isTextbook }) { self.model.edit(b) }
            case "loan":
                if let b = self.model.books.first(where: { $0.isOnLoan }) { self.model.edit(b) }
            default:
                self.model.createNew()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { window?.makeKeyAndOrderFront(nil) }
        return true
    }

    // MARK: - 窗口

    private func makeWindow() {
        let root = RootView(model: model)
        let hosting = NSHostingView(rootView: root)

        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1040, height: 690),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        w.title = "Shelf"
        w.contentView = hosting
        w.minSize = NSSize(width: 880, height: 540)
        w.setFrameAutosaveName("ShelfMainWindow")
        w.center()
        w.makeKeyAndOrderFront(nil)
        window = w

        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - 菜单

    private func buildMenu() {
        let mainMenu = NSMenu()

        // 应用菜单
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        let about = NSMenuItem(title: "关于 Shelf", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        appMenu.addItem(about)
        appMenu.addItem(.separator())
        let settings = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 Shelf", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = NSMenuItem(title: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthers)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 Shelf", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        // 文件
        let fileItem = NSMenuItem()
        mainMenu.addItem(fileItem)
        let fileMenu = NSMenu(title: "文件")
        let newBook = NSMenuItem(title: "新增图书", action: #selector(addBook), keyEquivalent: "n")
        newBook.target = self
        fileMenu.addItem(newBook)
        let export = NSMenuItem(title: "导出为 CSV…", action: #selector(exportCSV), keyEquivalent: "e")
        export.keyEquivalentModifierMask = [.command, .shift]
        export.target = self
        fileMenu.addItem(export)
        let backup = NSMenuItem(title: "导出完整备份…", action: #selector(exportBackup), keyEquivalent: "b")
        backup.keyEquivalentModifierMask = [.command, .shift]
        backup.target = self
        fileMenu.addItem(backup)
        let restore = NSMenuItem(title: "从备份恢复…", action: #selector(restoreBackup), keyEquivalent: "")
        restore.target = self
        fileMenu.addItem(restore)
        fileMenu.addItem(.separator())
        let openData = NSMenuItem(title: "在访达中显示数据文件夹", action: #selector(openDataFolder), keyEquivalent: "")
        openData.target = self
        fileMenu.addItem(openData)
        let openBackups = NSMenuItem(title: "在访达中显示历史备份", action: #selector(openBackupsFolder), keyEquivalent: "")
        openBackups.target = self
        fileMenu.addItem(openBackups)
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu

        // 编辑：缺了这一段，文本框里的 ⌘C / ⌘V 会失效
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu

        // 窗口
        let winItem = NSMenuItem()
        mainMenu.addItem(winItem)
        let winMenu = NSMenu(title: "窗口")
        winMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winMenu.addItem(withTitle: "缩放", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        winItem.submenu = winMenu
        NSApp.windowsMenu = winMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func addBook() {
        model.createNew()
    }

    @objc private func openDataFolder() {
        let dir = LibraryStore.rootDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    @objc private func openBackupsFolder() {
        let dir = LibraryStore.backupsDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    @objc private func exportBackup() {
        model.exportBackup()
    }

    @objc private func restoreBackup() {
        model.promptRestoreBackup()
    }

    @objc private func exportCSV() {
        if model.books.isEmpty {
            model.showBanner("书架还是空的，没有可导出的内容")
            return
        }
        if ExportService.presentSavePanel(books: model.books) {
            model.showBanner("已导出 \(model.books.count) 本")
        }
    }

    @objc private func openSettings() {
        if let window = settingsWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let root = SettingsView(updater: .shared)
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 410, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Shelf 设置"
        panel.contentViewController = NSHostingController(rootView: root)
        panel.delegate = self
        panel.isReleasedWhenClosed = false
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow = panel
    }

    private func showUpdatePrompt(_ info: UpdateInfo) {
        if let window = updateWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let root = UpdatePromptView(updater: .shared, info: info) { [weak self] in
            self?.updateWindow?.close()
        }
        let panel = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 360),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = "软件更新"
        panel.contentViewController = NSHostingController(rootView: root)
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        updateWindow = panel
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === updateWindow { updateWindow = nil }
        if window === settingsWindow { settingsWindow = nil }
    }

    @objc private func showAbout() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Shelf",
            .applicationVersion: AppVersion.current,
            .version: AppVersion.current,
            .credits: NSAttributedString(
                string: "个人图书管理\n数据存在本机，不会上传。",
                attributes: [.font: NSFont.systemFont(ofSize: 11),
                             .foregroundColor: NSColor.secondaryLabelColor])
        ])
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    app.run()
}
