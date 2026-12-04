import AppKit
import QuartzCore

/// 系统设置中的隐私页面。
enum PrivacyPane {
    case accessibility
    case screenRecording

    var settingsURL: URL? {
        let anchor =
            switch self {
            case .accessibility: "Privacy_Accessibility"
            case .screenRecording: "Privacy_ScreenCapture"
            }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
    }

    /// `tccutil` 中的服务名。
    var service: String {
        switch self {
        case .accessibility: "Accessibility"
        case .screenRecording: "ScreenCapture"
        }
    }

    var isGranted: Bool {
        switch self {
        case .accessibility: AXIsProcessTrusted()
        case .screenRecording: CGPreflightScreenCaptureAccess()
        }
    }
}

/// 权限引导：说明权限用途的窗口，加上叠在系统设置上、可把 RemoteTyper 直接拖进权限列表的拖动条。
/// 做法照搬 Barlet。
///
/// 不调用系统的授权提示（`AXIsProcessTrustedWithOptions`、`CGRequestScreenCaptureAccess`）：它们与本窗口同时出现
/// 会互相遮挡，且只把本程序以关闭状态加进列表。
///
/// 签名变化后（如从 ad-hoc 签名的旧版更新上来），列表里的旧条目看着开着却无效，往列表里拖也没有反应。
/// 因此点「允许」时先清掉本程序在该页面的旧条目，并退出已打开的系统设置让它重新读取列表，再引导拖入。
final class PermissionGuide: NSObject, NSWindowDelegate {
    private var window: PermissionWindow?
    private let dragGuide = SettingsDragGuide()
    /// 本次运行已清理过的页面。每个页面只清一次：屏幕录制授权要重新打开本程序才生效，
    /// 授权后再点「允许」时不能把刚给的授权清掉。
    private var clearedPanes: Set<PrivacyPane> = []

    override init() {
        super.init()
        dragGuide.onBack = { [weak self] _ in
            guard let window = self?.window else { return }
            Self.bringToFront(window)
        }
    }

    /// 显示权限窗口。
    func show() {
        let window = self.window ?? makeWindow()
        if AXIsProcessTrusted() { window.accessibilityDidGrant() }
        Self.bringToFront(window)
    }

    /// 把窗口放到最前面。macOS 14 起激活是协作式的：前台 App 不让出时（如从终端 `open`、登录时启动）
    /// `activate()` 不生效，窗口会留在其他窗口后面，因此再强制前置一次。
    private static func bringToFront(_ window: NSWindow) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    /// 已获得辅助功能权限：收起拖动条，该行显示「已允许」。
    /// 可选的屏幕录制权限也已有时，片刻后自动关闭窗口；否则留给用户决定是否开启，点「完成」关闭。
    func accessibilityDidGrant() {
        if dragGuide.pane == .accessibility { dragGuide.dismiss() }
        guard let window else { return }
        window.accessibilityDidGrant()
        guard window.screenRecordingRow.isAllowed else { return }
        Task { [weak window] in
            try? await Task.sleep(for: .seconds(1.2))
            window?.close()
        }
    }

    private func makeWindow() -> PermissionWindow {
        let window = PermissionWindow()
        window.delegate = self
        window.accessibilityRow.onAllow = { [weak self] buttonFrame in
            self?.allow(.accessibility, from: buttonFrame)
        }
        window.screenRecordingRow.onAllow = { [weak self, weak window] buttonFrame in
            // 屏幕录制权限要重新打开本程序后才生效，「完成」改为「重新打开」
            window?.screenRecordingRequested()
            self?.allow(.screenRecording, from: buttonFrame)
        }
        window.center()
        self.window = window
        return window
    }

    /// 打开系统设置并显示拖动条。还没授权时先清掉旧条目。
    private func allow(_ pane: PrivacyPane, from buttonFrame: CGRect) {
        guard !pane.isGranted, clearedPanes.insert(pane).inserted else {
            dragGuide.present(pane, from: buttonFrame)
            return
        }
        Task {
            await Self.clearStaleEntry(pane)
            dragGuide.present(pane, from: buttonFrame)
        }
    }

    /// 删掉本程序在该页面的条目（没有条目时什么也不做），再退出系统设置：它开着时会沿用旧列表，拖进去仍没有反应。
    /// `tccutil reset` 只动本程序自己的条目，不需要管理员权限。
    private static func clearStaleEntry(_ pane: PrivacyPane) async {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let service = pane.service
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
            process.arguments = ["reset", service, bundleID]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return }
            process.waitUntilExit()
        }.value
        let settings = NSRunningApplication.runningApplications(
            withBundleIdentifier: SettingsDragGuide.settingsBundleID)
        guard !settings.isEmpty else { return }
        for app in settings { app.terminate() }
        // 等它退出再打开，否则打开的还是旧进程
        var waited = 0
        while waited < 30, settings.contains(where: { !$0.isTerminated }) {
            try? await Task.sleep(for: .milliseconds(100))
            waited += 1
        }
    }

    func windowWillClose(_ notification: Notification) {
        // 关掉窗口表示设置结束（或暂不授权），拖动条也一起收起，免得之后打开系统设置时又冒出来
        dragGuide.dismiss()
        if (notification.object as? PermissionWindow) === window { window = nil }
    }
}

// MARK: - 权限窗口

/// 说明权限用途的窗口：App 图标、标题、说明、各项权限（「允许」按钮，授权后变为「已允许」），底部「完成」。
final class PermissionWindow: NSWindow {
    let accessibilityRow: PermissionRow
    /// 可选：截图识别远程输入法。
    let screenRecordingRow: PermissionRow
    /// 获得辅助功能权限后才可用。
    let doneButton = NSButton()
    /// 点过屏幕录制的「允许」：要重新打开本程序才生效。
    private var relaunchesOnDone = false

    init() {
        // macOS 27 把「隐私与安全性」中的「辅助功能」改名为「设备控制和数据访问」，按系统上实际的名称显示
        let accessibilityName =
            if #available(macOS 27, *) {
                String(localized: "Device Control and Data Access")
            } else {
                String(localized: "Accessibility")
            }
        accessibilityRow = PermissionRow(
            symbol: "keyboard", name: accessibilityName,
            purpose: String(localized: "Type text into the remote window"))
        screenRecordingRow = PermissionRow(
            symbol: "camera.viewfinder", name: String(localized: "Screen Recording (Optional)"),
            purpose: String(localized: "Detect whether the remote input method is 中 or EN"))
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 440, height: 300),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        // 屏幕录制权限要等重新打开 App 后才查得到，打开窗口时已有就直接显示「已允许」
        if CGPreflightScreenCaptureAccess() { screenRecordingRow.showAllowed() }
        contentView = makeContent()
        setContentSize(contentView?.fittingSize ?? CGSize(width: 440, height: 300))
    }

    func accessibilityDidGrant() {
        accessibilityRow.showAllowed()
        doneButton.isEnabled = true
        doneButton.keyEquivalent = "\r"
    }

    func screenRecordingRequested() {
        relaunchesOnDone = true
        doneButton.title = String(localized: "Reopen RemoteTyper")
    }

    @objc private func doneClicked() {
        close()
        if relaunchesOnDone { Self.relaunch() }
    }

    /// 启动一个新实例后退出当前实例。
    private static func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            Task { @MainActor in NSApp.terminate(nil) }
        }
    }

    private func makeContent() -> NSView {
        let width: CGFloat = 440
        let inset: CGFloat = 32

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.widthAnchor.constraint(equalToConstant: 72).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 72).isActive = true

        let title = NSTextField(labelWithString: String(localized: "Enable RemoteTyper"))
        title.font = .systemFont(ofSize: 20, weight: .bold)

        let body = Self.wrappingLabel(
            String(localized: "RemoteTyper uses these permissions only for the app you choose to type into."),
            size: 13, color: .secondaryLabelColor, width: width - inset * 2)

        let footnote = Self.wrappingLabel(
            String(
                localized:
                    "Turned on but still not working? Select RemoteTyper in the list, remove it with “−”, then drag it in again."
            ),
            size: 11, color: .tertiaryLabelColor, width: width - inset * 2)

        doneButton.title = String(localized: "Done")
        doneButton.bezelStyle = .push
        doneButton.controlSize = .large
        doneButton.isEnabled = false
        doneButton.target = self
        doneButton.action = #selector(doneClicked)

        let rows = [accessibilityRow, screenRecordingRow]
        for row in rows { row.widthAnchor.constraint(equalToConstant: width - inset * 2).isActive = true }
        let stack = NSStackView(views: [icon, title, body] + rows + [footnote, doneButton])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 10
        stack.setCustomSpacing(14, after: icon)
        stack.setCustomSpacing(20, after: body)
        stack.setCustomSpacing(14, after: rows[rows.count - 1])
        stack.setCustomSpacing(18, after: footnote)
        stack.edgeInsets = NSEdgeInsets(top: 40, left: inset, bottom: 24, right: inset)
        stack.widthAnchor.constraint(equalToConstant: width).isActive = true
        return stack
    }

    private static func wrappingLabel(_ text: String, size: CGFloat, color: NSColor, width: CGFloat) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: size)
        label.textColor = color
        label.alignment = .center
        label.isSelectable = false
        label.preferredMaxLayoutWidth = width
        return label
    }
}

/// 权限窗口中的一行：图标、名称与用途，右侧「允许」按钮，授权后换成「已允许」。
final class PermissionRow: NSStackView {
    /// 点击「允许」：参数为按钮位置（Cocoa 屏幕坐标），拖动条从这里飞出。
    var onAllow: ((CGRect) -> Void)?
    private(set) var isAllowed = false

    private let allowButton = NSButton()
    private let allowedView = NSStackView()

    init(symbol: String, name: String, purpose: String) {
        super.init(frame: .zero)
        let symbolView = NSImageView(
            image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        symbolView.symbolConfiguration = .init(pointSize: 24, weight: .regular)
        symbolView.contentTintColor = .controlAccentColor
        symbolView.widthAnchor.constraint(equalToConstant: 32).isActive = true

        let nameLabel = NSTextField(labelWithString: name)
        nameLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        let purposeLabel = NSTextField(labelWithString: purpose)
        purposeLabel.font = .systemFont(ofSize: 11)
        purposeLabel.textColor = .secondaryLabelColor
        purposeLabel.lineBreakMode = .byTruncatingTail
        purposeLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let texts = NSStackView(views: [nameLabel, purposeLabel])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2

        allowButton.title = String(localized: "Allow")
        allowButton.bezelStyle = .push
        allowButton.target = self
        allowButton.action = #selector(allowClicked)

        let allowedLabel = NSTextField(labelWithString: String(localized: "Allowed"))
        allowedLabel.font = .systemFont(ofSize: 13, weight: .medium)
        allowedLabel.textColor = .secondaryLabelColor
        let check = NSImageView(
            image: NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil) ?? NSImage())
        check.contentTintColor = .systemGreen
        allowedView.setViews([allowedLabel, check], in: .leading)
        allowedView.spacing = 4
        allowedView.isHidden = true

        setViews([symbolView, texts], in: .leading)
        setViews([allowButton, allowedView], in: .trailing)
        orientation = .horizontal
        alignment = .centerY
        spacing = 12
        edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.08).cgColor
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showAllowed() {
        isAllowed = true
        allowButton.isHidden = true
        allowedView.isHidden = false
    }

    @objc private func allowClicked() {
        guard let window else { return }
        onAllow?(window.convertToScreen(allowButton.convert(allowButton.bounds, to: nil)))
    }
}

// MARK: - 系统设置上的拖动条

/// 叠在系统设置窗口下部的拖动条，跟随窗口移动；系统设置不在前台时隐藏。
///
/// 系统设置窗口的位置只能轮询（没有辅助功能权限，收不到窗口移动通知）。为了跟得紧又不费电：
/// - 找到窗口后只查这一个窗口的位置（`WindowList.frame(of:)`，单次约 0.12ms），不再取全量窗口列表；
/// - 窗口几乎都是被鼠标拖动的：监视全局鼠标拖动（鼠标事件不需要辅助功能权限），按住拖动期间按屏幕刷新率跟随，
///   松开即停；
/// - 其余情况（键盘平铺窗口等）靠低频检查：每 0.5 秒查一次，发现在动就提到每秒 30 次，静止 0.5 秒后降回；
/// - 系统设置不在前台时完全停止，等它重新激活的通知再恢复。
final class SettingsDragGuide: NSObject {
    /// 点击返回按钮。参数为当前引导的页面。
    var onBack: ((PrivacyPane) -> Void)?
    private(set) var pane: PrivacyPane?

    nonisolated static let settingsBundleID = "com.apple.systempreferences"
    private static let idleInterval: TimeInterval = 0.5
    private static let movingInterval: TimeInterval = 1.0 / 30
    /// 打开系统设置后等它的窗口出现的最长时间。
    private static let launchTimeout: TimeInterval = 5

    private var panel: DragGuidePanel?
    private var settingsWindow: CGWindowID?
    private var lastSettingsFrame: CGRect?
    private var lastMove: CFTimeInterval = 0
    private var presentedAt: CFTimeInterval = 0
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var mouseMonitor: Any?
    /// 鼠标拖动期间按屏幕刷新率跟随系统设置窗口。
    private var followLink: CADisplayLink?
    /// 拖动条首次出现时从这里飞出（Cocoa 屏幕坐标）；出现后清空。
    private var launchSource: CGRect?
    private var launch: LaunchAnimation?

    /// 打开系统设置的对应页面，并在其窗口上显示拖动条。
    /// - Parameters:
    ///   - pane: 要打开的隐私页面。
    ///   - source: 拖动条飞出的起点（如「允许」按钮的位置，Cocoa 屏幕坐标）；nil 时直接出现。
    func present(_ pane: PrivacyPane, from source: CGRect?) {
        dismiss()
        guard let url = pane.settingsURL else { return }
        self.pane = pane
        let panel = DragGuidePanel()
        panel.onBack = { [weak self] in
            self?.dismiss()
            self?.onBack?(pane)
        }
        panel.onDraggingApp = { [weak self] dragging in self?.draggingAppDidChange(dragging) }
        self.panel = panel
        launchSource = source
        presentedAt = CACurrentMediaTime()
        NSWorkspace.shared.open(url)

        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) {
                [weak self] _ in MainActor.assumeIsolated { self?.tick() }
            },
            center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) {
                [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let isSettings = app?.bundleIdentifier == Self.settingsBundleID
                MainActor.assumeIsolated { if isSettings { self?.dismiss() } }
            },
        ]
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) {
            [weak self] event in
            let dragging = event.type == .leftMouseDragged
            MainActor.assumeIsolated { self?.mouseDidChange(dragging: dragging) }
        }
        schedule(after: 0.1)
    }

    func dismiss() {
        timer?.invalidate()
        timer = nil
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers = []
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        stopFollowing()
        launch?.stop()
        launch = nil
        panel?.orderOut(nil)
        panel = nil
        pane = nil
        settingsWindow = nil
        lastSettingsFrame = nil
        launchSource = nil
    }

    /// 正在从拖动条拖出本程序：拖动期间拖动条不需要跟随，暂停查询，免得在拖动的事件循环里插队；松手后恢复。
    private func draggingAppDidChange(_ dragging: Bool) {
        if dragging {
            timer?.invalidate()
            timer = nil
            stopFollowing()
        } else {
            tick()
        }
    }

    /// 鼠标在其他 App 中拖动或松开。拖动事件很密（随鼠标回报率），这里只负责启停跟随，不在事件里查位置。
    private func mouseDidChange(dragging: Bool) {
        if dragging {
            guard followLink == nil, let panel, panel.isVisible, frontmostSettingsPID() != nil else { return }
            let link = (panel.screen ?? NSScreen.main)?.displayLink(target: self, selector: #selector(follow(_:)))
            link?.add(to: .main, forMode: .common)
            followLink = link
        } else if followLink != nil {
            stopFollowing()
            // 松开后补一次，并回到低频检查（窗口可能吸附到屏幕边缘后再停下）
            tick()
        }
    }

    @objc private func follow(_ link: CADisplayLink) {
        guard let panel, let settingsWindow, let frame = WindowList.frame(of: settingsWindow) else { return }
        guard frame != lastSettingsFrame else { return }
        lastSettingsFrame = frame
        lastMove = CACurrentMediaTime()
        place(panel, over: frame)
    }

    private func stopFollowing() {
        followLink?.invalidate()
        followLink = nil
    }

    private func schedule(after interval: TimeInterval) {
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = interval * 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard let panel else { return }
        // 鼠标拖动中由跟随负责，这里不重复查询
        if followLink != nil {
            schedule(after: Self.idleInterval)
            return
        }
        guard let settingsPID = frontmostSettingsPID() else {
            // 系统设置不在前台：隐藏并停止轮询，它重新激活时通知会再调用这里。
            // 刚打开时系统设置还没来得及到前台，继续等一会儿
            hide(panel)
            stopFollowing()
            timer?.invalidate()
            timer = nil
            if lastSettingsFrame == nil, CACurrentMediaTime() - presentedAt < Self.launchTimeout {
                schedule(after: 0.1)
            }
            return
        }
        guard let frame = settingsWindowFrame(pid: settingsPID) else {
            // 窗口还没出现
            hide(panel)
            schedule(after: 0.1)
            return
        }

        let now = CACurrentMediaTime()
        if frame != lastSettingsFrame {
            lastSettingsFrame = frame
            lastMove = now
            place(panel, over: frame)
        } else if !panel.isVisible {
            // 系统设置切回前台，窗口没动过
            place(panel, over: frame)
        }
        let moving = now - lastMove < 0.5
        schedule(after: moving ? Self.movingInterval : Self.idleInterval)
    }

    /// 隐藏拖动条。出场动画中途被打断时直接结束，下次显示时恢复原尺寸。
    private func hide(_ panel: DragGuidePanel) {
        launch?.stop()
        launch = nil
        panel.orderOut(nil)
    }

    private func frontmostSettingsPID() -> pid_t? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == Self.settingsBundleID else {
            return nil
        }
        return app.processIdentifier
    }

    /// 系统设置主窗口的位置（全局屏幕坐标）。先查已知窗口；不存在了再从全量列表里找最大的普通窗口。
    private func settingsWindowFrame(pid: pid_t) -> CGRect? {
        if let settingsWindow, let frame = WindowList.frame(of: settingsWindow) {
            return frame
        }
        let candidate = WindowList.onScreenWindows()
            .filter { $0.ownerPID == pid && $0.layer == 0 }
            .filter { $0.frame.width > 320 && $0.frame.height > 240 }
            .max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        settingsWindow = candidate?.id
        return candidate?.frame
    }

    /// 放在系统设置右侧内容区的下部；内容区放不下时贴右边缘，并保持在屏幕可见范围内。
    /// 离窗口底边留出权限列表的「+ −」一栏：列表较长时它在窗口最下方，提示里也要用到「−」。
    private func place(_ panel: DragGuidePanel, over globalFrame: CGRect) {
        let settings = WindowList.cocoaRect(globalFrame)
        let size = panel.frame.size
        // 系统设置左侧边栏约 215pt，各版本差别不大，估值即可
        let contentMinX = settings.minX + min(215, settings.width * 0.35)
        var origin = CGPoint(
            x: contentMinX + (settings.maxX - contentMinX - size.width) / 2,
            y: settings.minY + 44)
        origin.x = max(min(origin.x, settings.maxX - size.width - 12), settings.minX + 12)
        let screen = NSScreen.screens.first { $0.frame.intersects(settings) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            origin.x = max(min(origin.x, visible.maxX - size.width - 8), visible.minX + 8)
            origin.y = max(min(origin.y, visible.maxY - size.height - 8), visible.minY + 8)
        }
        let target = CGRect(origin: origin, size: size)

        if let launch {
            launch.target = target
            return
        }
        if let source = launchSource, !source.isEmpty {
            launchSource = nil
            let launch = LaunchAnimation(panel: panel, from: source, to: target)
            launch.onFinish = { [weak self] in self?.launch = nil }
            self.launch = launch
            launch.start()
            return
        }
        panel.setFrameOrigin(origin)
        if !panel.isVisible {
            panel.setContentScale(1)
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        }
    }
}

/// 拖动条的出场动画：从起点沿向上拱起的曲线飞到目标位置，同时由小变大。
///
/// 只在动画的约 0.7 秒内按屏幕刷新驱动，结束即停。
private final class LaunchAnimation: NSObject {
    var target: CGRect
    var onFinish: (() -> Void)?

    private static let duration: CFTimeInterval = 0.72
    private weak var panel: DragGuidePanel?
    private let source: CGRect
    private var startTime: CFTimeInterval = 0
    private var displayLink: CADisplayLink?

    init(panel: DragGuidePanel, from source: CGRect, to target: CGRect) {
        self.panel = panel
        self.source = source
        self.target = target
    }

    func start() {
        guard let panel else { return }
        startTime = CACurrentMediaTime()
        step()
        panel.orderFrontRegardless()
        let link = panel.displayLink(target: self, selector: #selector(displayLinkFired(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func displayLinkFired(_ link: CADisplayLink) {
        step()
    }

    private func step() {
        guard let panel else { return stop() }
        let elapsed = CACurrentMediaTime() - startTime
        let progress = elapsed >= Self.duration ? 1 : Self.spring(elapsed)

        // 中心沿二次贝塞尔曲线移动，控制点在两端中点上方，形成向上拱起的弧线
        let from = CGPoint(x: source.midX, y: source.midY)
        let to = CGPoint(x: target.midX, y: target.midY)
        let lift = min(140, max(44, hypot(to.x - from.x, to.y - from.y) * 0.18))
        let control = CGPoint(x: (from.x + to.x) / 2, y: max(from.y, to.y) + lift)
        let t = progress
        let u = 1 - t
        let center = CGPoint(
            x: u * u * from.x + 2 * u * t * control.x + t * t * to.x,
            y: u * u * from.y + 2 * u * t * control.y + t * t * to.y)

        // 窗口保持最终尺寸，内容按比例缩放：直接改窗口尺寸会让内容布局随之挤压变形
        let startScale = min(1, max(0.2, source.width / target.width))
        panel.setContentScale(startScale + (1 - startScale) * t)
        panel.alphaValue = 0.6 + 0.4 * t
        panel.setFrameOrigin(CGPoint(x: center.x - target.width / 2, y: center.y - target.height / 2))

        if progress >= 1 {
            stop()
            onFinish?()
        }
    }

    /// 临界阻尼弹簧（响应时间 0.72 秒）在 t 时刻的进度，0～1。
    private static func spring(_ t: CFTimeInterval) -> CGFloat {
        let omega = 2 * Double.pi / duration
        return CGFloat(min(1, 1 - exp(-omega * t) * (1 + omega * t)))
    }
}

/// 拖动条面板：返回按钮、提示文字和可拖动的 本程序一行。不激活、不成为主窗口，系统设置始终保持在前台。
private final class DragGuidePanel: NSPanel {
    var onBack: (() -> Void)?
    /// 开始、结束拖动本程序一行。
    var onDraggingApp: ((Bool) -> Void)?

    private let content = NSView()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .fullScreenAuxiliary]

        let size = layOut()
        let background = Self.makeBackground(around: content, cornerRadius: 16)
        background.frame = CGRect(origin: .zero, size: size)
        let root = NSView(frame: background.frame)
        root.wantsLayer = true
        root.addSubview(background)
        contentView = root
        setContentSize(size)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// 圆角毛玻璃背景：macOS 26 起用玻璃效果，之前用 `NSVisualEffectView` 加圆角遮罩。
    private static func makeBackground(around content: NSView, cornerRadius: CGFloat) -> NSView {
        if #available(macOS 26, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = cornerRadius
            glass.contentView = content
            return glass
        }
        let effect = NSVisualEffectView()
        effect.material = .menu
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.maskImage = NSImage(
            size: CGSize(width: cornerRadius * 2 + 1, height: cornerRadius * 2 + 1), flipped: false
        ) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        effect.maskImage?.capInsets = NSEdgeInsets(
            top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius)
        effect.maskImage?.resizingMode = .stretch
        // 遮罩只作用于材质本身，内容视图要自己裁圆角
        content.wantsLayer = true
        content.layer?.cornerRadius = cornerRadius
        content.layer?.masksToBounds = true
        content.frame = effect.bounds
        content.autoresizingMask = [.width, .height]
        effect.addSubview(content)
        return effect
    }

    /// 以中心为基准缩放内容（出场动画用）。
    func setContentScale(_ scale: CGFloat) {
        guard let layer = contentView?.layer else { return }
        let size = frame.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.setAffineTransform(
            CGAffineTransform(
                a: scale, b: 0, c: 0, d: scale,
                tx: (1 - scale) * size.width / 2, ty: (1 - scale) * size.height / 2))
        CATransaction.commit()
        invalidateShadow()
    }

    @objc private func backClicked() {
        onBack?()
    }

    /// 摆放内容并返回面板尺寸。宽度随提示文字长短变化（各语言不同）。
    private func layOut() -> CGSize {
        let back = NSButton(
            image: NSImage(systemSymbolName: "chevron.left", accessibilityDescription: nil) ?? NSImage(),
            target: self, action: #selector(backClicked))
        back.bezelStyle = .circular
        back.isBordered = true
        back.controlSize = .large

        let arrow = NSImageView(
            image: NSImage(systemSymbolName: "arrow.up", accessibilityDescription: nil) ?? NSImage())
        arrow.symbolConfiguration = .init(pointSize: 22, weight: .bold)
        arrow.contentTintColor = .controlAccentColor

        let hint = NSTextField(
            wrappingLabelWithString: String(
                localized: "Drag RemoteTyper into the list above, or turn it on if it's already there."))
        hint.font = .systemFont(ofSize: 13, weight: .medium)
        hint.textColor = .secondaryLabelColor
        hint.isSelectable = false
        hint.maximumNumberOfLines = 2

        let row = AppDragRow()
        row.onDragging = { [weak self] dragging in self?.onDraggingApp?(dragging) }

        let rowLeft: CGFloat = 60
        let hintLeft = rowLeft + 34
        let right: CGFloat = 18
        // 一行放得下就按文字宽度定面板宽度；放不下（各语言长短不同）时面板取最宽，文字折成两行，面板随之增高
        let maxWidth: CGFloat = 560
        let oneLine = hint.cell?.cellSize(forBounds: CGRect(x: 0, y: 0, width: 10_000, height: 100)) ?? .zero
        let width = min(max(hintLeft + ceil(oneLine.width) + right, 400), maxWidth)
        let hintWidth = width - hintLeft - right
        let hintHeight = ceil(
            hint.cell?.cellSize(forBounds: CGRect(x: 0, y: 0, width: hintWidth, height: 1_000)).height
                ?? oneLine.height)
        // 提示按文字高度排，箭头对齐第一行（比文字略高，上下稍微超出文字，落在边距里）
        let arrowSize: CGFloat = 26
        let rowHeight: CGFloat = 42
        let gap: CGFloat = 10
        let top: CGFloat = 14
        let height = 14 + rowHeight + gap + hintHeight + top

        // 坐标原点在左下角；提示在上，可拖动的一行在下
        row.frame = CGRect(x: rowLeft, y: 14, width: width - rowLeft - right, height: rowHeight)
        back.frame = CGRect(x: 16, y: 14 + (rowHeight - 30) / 2, width: 30, height: 30)
        hint.frame = CGRect(x: hintLeft, y: 14 + rowHeight + gap, width: hintWidth, height: hintHeight)
        let firstLineMidY = hint.frame.maxY - ceil(oneLine.height) / 2
        arrow.frame = CGRect(x: rowLeft, y: firstLineMidY - arrowSize / 2, width: arrowSize, height: arrowSize)
        [back, arrow, hint, row].forEach(content.addSubview)
        return CGSize(width: width, height: height)
    }
}

/// 可拖动的 RemoteTyper 一行（App 图标与名称）。拖出的是 本程序 .app 的文件地址，与从访达拖入效果相同。
private final class AppDragRow: NSView, NSDraggingSource {
    /// 开始、结束拖动。
    var onDragging: ((Bool) -> Void)?
    private var mouseDownEvent: NSEvent?
    /// 拖动时跟随光标的图像，按下时就画好，开始移动时不再绘制。
    /// 拖动过程本身仍可能发顿：系统的拖动实现每帧都同步向窗口服务器查询并调整拖动图像窗口（实测约占拖动时间的三成），
    /// 窗口服务器一忙就掉帧，本程序无法改变。
    private var dragImage: NSImage?

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 0.5

        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
        icon.imageScaling = .scaleProportionallyUpOrDown
        let name = NSTextField(labelWithString: Self.appName)
        name.font = .systemFont(ofSize: 14, weight: .semibold)
        let stack = NSStackView(views: [icon, name])
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 26),
            icon.heightAnchor.constraint(equalToConstant: 26),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        addTrackingArea(
            NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? "RemoteTyper"
    }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        layer?.backgroundColor = NSColor.white.withAlphaComponent(dark ? 0.08 : 0.7).cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
        // 深浅色切换后重画拖动图像
        dragImage = nil
    }

    override var wantsUpdateLayer: Bool { true }

    // 面板不激活，第一次按下就要能开始拖动
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // 面板不会成为 key window，光标矩形不生效，进出时自己设置光标
    override func mouseEntered(with event: NSEvent) { NSCursor.openHand.set() }
    override func mouseExited(with event: NSEvent) { NSCursor.arrow.set() }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        if dragImage == nil { dragImage = snapshot() }
        NSCursor.closedHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let mouseDownEvent else { return }
        self.mouseDownEvent = nil
        let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
        item.setDraggingFrame(bounds, contents: dragImage ?? snapshot())
        let session = beginDraggingSession(with: [item], event: mouseDownEvent, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    override func mouseUp(with event: NSEvent) {
        mouseDownEvent = nil
        NSCursor.openHand.set()
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
        -> NSDragOperation
    {
        .copy
    }

    // 拖动时原位置留空，看起来像把这一行拿走了
    func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
        alphaValue = 0
        onDragging?(true)
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        alphaValue = 1
        onDragging?(false)
    }

    private func snapshot() -> NSImage {
        let image = NSImage(size: bounds.size)
        if let rep = bitmapImageRepForCachingDisplay(in: bounds) {
            cacheDisplay(in: bounds, to: rep)
            image.addRepresentation(rep)
        }
        return image
    }
}
