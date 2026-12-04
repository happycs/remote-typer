import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var mainWindow: MainWindowController?
    private let permissionGuide = PermissionGuide()
    private let updater = Updater()
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        let mainWindow = MainWindowController()
        mainWindow.onNeedAccessibility = { [weak self] in self?.requestAccessibility() }
        mainWindow.onNeedScreenRecording = { [weak self] in self?.permissionGuide.show() }
        mainWindow.isUpdating = { [weak self] in self?.updater.isBusy == true }
        updater.canUpdate = { [weak mainWindow] in mainWindow?.isTyping != true }
        self.mainWindow = mainWindow
        mainWindow.show()
        NSApp.activate()
        if !AXIsProcessTrusted() { requestAccessibility() }
        Snapshot.writeIfRequested(mainWindow)
        SelfTest.runIfRequested(mainWindow)
        UpdateDemo.runIfRequested()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        updater.cancelForTermination { NSApp.reply(toApplicationShouldTerminate: true) }
            ? .terminateLater : .terminateNow
    }

    @objc private func checkForUpdates() {
        updater.checkForUpdates()
    }

    // MARK: - 权限

    /// 显示权限引导窗口，并在授权前每秒检查一次。不弹系统的授权提示，原因见 `PermissionGuide`。
    private func requestAccessibility() {
        permissionGuide.show()
        guard !AXIsProcessTrusted(), permissionTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, AXIsProcessTrusted() else { return }
                self.permissionTimer?.invalidate()
                self.permissionTimer = nil
                self.permissionGuide.accessibilityDidGrant()
            }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    @objc private func showPermissions() {
        requestAccessibility()
    }

    // MARK: - 菜单

    /// 没有菜单时 ⌘V 等快捷键无效。
    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: String(localized: "About RemoteTyper"),
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        let update = appMenu.addItem(
            withTitle: String(localized: "Check for Updates…"), action: #selector(checkForUpdates), keyEquivalent: "")
        update.target = self
        appMenu.addItem(.separator())
        let permissions = appMenu.addItem(
            withTitle: String(localized: "Permissions…"), action: #selector(showPermissions), keyEquivalent: "")
        permissions.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(
            withTitle: String(localized: "Quit RemoteTyper"), action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editMenu = NSMenu(title: String(localized: "Edit"))
        editMenu.addItem(withTitle: String(localized: "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: String(localized: "Redo"), action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: String(localized: "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: String(localized: "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: String(localized: "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(
            withTitle: String(localized: "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = editMenu
        main.addItem(editItem)

        return main
    }
}

/// 调试用：设置环境变量 REMOTETYPER_SNAPSHOT=文件.png 时，把主窗口、设置面板、更新进度和权限窗口画成图片后退出，用来检查布局。
enum Snapshot {
    static func writeIfRequested(_ controller: MainWindowController) {
        guard let path = ProcessInfo.processInfo.environment["REMOTETYPER_SNAPSHOT"] else { return }
        Task {
            if let text = ProcessInfo.processInfo.environment["REMOTETYPER_SNAPSHOT_TEXT"] { controller.setText(text) }
            try? await Task.sleep(for: .milliseconds(500))
            if let frameView = controller.window.contentView?.superview { write(frameView, to: path) }
            // 设置面板放进窗口再截：SwiftUI 表单不在窗口中时控件位置不准
            let settings = SettingsViewController(host: controller)
            let view = settings.view
            let settingsWindow = NSWindow(
                contentRect: CGRect(origin: .zero, size: view.fittingSize), styleMask: [.borderless],
                backing: .buffered, defer: false)
            settingsWindow.contentView = view
            try? await Task.sleep(for: .milliseconds(300))
            view.layoutSubtreeIfNeeded()
            write(view, to: path.replacingOccurrences(of: ".png", with: "-settings.png"))
            let update = UpdateProgressWindow()
            let version = "0.1.3"
            update.beginDownload(String(localized: "Downloading RemoteTyper \(version)…"), expected: 100)
            update.updateDownload(received: 54, expected: 100)
            update.orderFront(nil)
            try? await Task.sleep(for: .milliseconds(300))
            if let frameView = update.contentView?.superview {
                write(frameView, to: path.replacingOccurrences(of: ".png", with: "-update.png"))
            }
            update.orderOut(nil)
            let guide = PermissionWindow()
            if let content = guide.contentView {
                write(content, to: path.replacingOccurrences(of: ".png", with: "-permissions.png"))
            }
            NSApp.terminate(nil)
        }
    }

    private static func write(_ view: NSView, to path: String) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
