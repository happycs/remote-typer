import Foundation
import RemoteTyperCore

/// 设置项，保存在 UserDefaults。只保存选项，不保存发送过的文字和截图（校准结果见 `CalibrationStore`）。
enum Preferences {
    private static let defaults = UserDefaults.standard

    static var asciiMethod: AsciiMethod {
        get { AsciiMethod(rawValue: defaults.integer(forKey: "asciiMethod")) ?? .keyCode }
        set { defaults.set(newValue.rawValue, forKey: "asciiMethod") }
    }

    /// 换了键名：旧键「chineseMethod」中 0 表示 Alt 编码，已证实打不出中文，不沿用，默认改为转义。
    static var chineseMethod: ChineseMethod {
        // 主窗口只提供 bash 和 PowerShell 两种；以前存过的其他值按 bash 处理
        get {
            defaults.integer(forKey: "chineseInput") == ChineseMethod.powerShell.rawValue ? .powerShell : .shellEscape
        }
        set { defaults.set(newValue.rawValue, forKey: "chineseInput") }
    }

    static var codePage: CodePage {
        get { CodePage(rawValue: defaults.integer(forKey: "codePage")) ?? .simplifiedChinese }
        set { defaults.set(newValue.rawValue, forKey: "codePage") }
    }

    static let speedChoices = [5, 10, 20, 30, 50]
    /// 每秒发送的字符数。默认 10：实测 20 时 Notepad++ 弹出补全列表的瞬间漏掉了一个空格，10 时没有。
    static var charactersPerSecond: Int {
        get {
            speedChoices.contains(defaults.integer(forKey: "charactersPerSecond"))
                ? defaults.integer(forKey: "charactersPerSecond") : 10
        }
        set { defaults.set(newValue, forKey: "charactersPerSecond") }
    }

    static var sendsReturn: Bool {
        get { defaults.bool(forKey: "sendsReturn") }
        set { defaults.set(newValue, forKey: "sendsReturn") }
    }

    static var switchesMacInputSource: Bool {
        get { defaults.object(forKey: "switchesMacInputSource") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "switchesMacInputSource") }
    }

    static var toggleKey: ToggleKey {
        get { ToggleKey(rawValue: defaults.integer(forKey: "toggleKey")) ?? .shift }
        set { defaults.set(newValue.rawValue, forKey: "toggleKey") }
    }

    static let settleChoices = [300, 500, 800, 1200, 2000]
    /// 按切换键后等远程画面刷新的时间，毫秒。
    static var settleMilliseconds: Int {
        get {
            settleChoices.contains(defaults.integer(forKey: "settleMilliseconds"))
                ? defaults.integer(forKey: "settleMilliseconds") : 800
        }
        set { defaults.set(newValue, forKey: "settleMilliseconds") }
    }

    static var windowOpacity: Double {
        get { defaults.object(forKey: "windowOpacity") as? Double ?? 1 }
        set { defaults.set(newValue, forKey: "windowOpacity") }
    }

    /// 不贴边时窗口是否浮在其他窗口上面。默认开着，方便对着远程桌面写；关掉后回到普通层级。
    static var keepsWindowFloating: Bool {
        get { defaults.object(forKey: "keepsWindowFloating") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "keepsWindowFloating") }
    }

    /// 贴边后切到远程桌面时，是否把剪贴板填进空的输入框。默认关着，避免未经确认就读剪贴板。
    static var fillsFromClipboardWhenSessionAppears: Bool {
        get { defaults.bool(forKey: "fillsFromClipboardWhenSessionAppears") }
        set { defaults.set(newValue, forKey: "fillsFromClipboardWhenSessionAppears") }
    }

    /// 发送前是否把鼠标移进远程画面。UU 远程不这么做就收不到键；关掉后不挪鼠标。校准始终不挪。
    static var parksMouseInTargetWindow: Bool {
        get { defaults.object(forKey: "parksMouseInTargetWindow") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "parksMouseInTargetWindow") }
    }

    /// 上次选中的目标 App。下次打开时如果它在运行，并且当时是贴边，就按它自己的参数贴回去。
    static var lastTargetAppID: String? {
        get { defaults.string(forKey: "lastTargetAppID") }
        set { defaults.set(newValue, forKey: "lastTargetAppID") }
    }

    /// 这个 App 上次贴的边。没有值表示不贴边。
    static func dockEdge(for appID: String) -> DockEdge? {
        guard let raw = number(profile(for: appID)["edge"]) else { return nil }
        return DockEdge(rawValue: Int(raw))
    }

    static func setDockEdge(_ edge: DockEdge?, for appID: String) {
        update(appID) { profile in
            if let edge {
                profile["edge"] = edge.rawValue
            } else {
                profile.removeValue(forKey: "edge")
            }
        }
    }

    /// 这个 App 在左右或上下贴边上，使用者拖过之后记住的尺寸。没拖过则没有值。
    static func savedDockSize(for edge: DockEdge, appID: String) -> CGSize? {
        let profile = profile(for: appID)
        let prefix = edge.isVertical ? "side" : "bar"
        guard let width = number(profile[prefix + "W"]), let height = number(profile[prefix + "H"]) else { return nil }
        return WindowDock.clamp(CGSize(width: width, height: height), for: edge)
    }

    static func setDockSize(_ size: CGSize, for edge: DockEdge, appID: String) {
        let clamped = WindowDock.clamp(size, for: edge)
        let prefix = edge.isVertical ? "side" : "bar"
        update(appID) { profile in
            profile[prefix + "W"] = clamped.width
            profile[prefix + "H"] = clamped.height
        }
    }

    private static func profile(for appID: String) -> [String: Any] {
        let all = defaults.dictionary(forKey: "dockApps") ?? [:]
        return all[appID] as? [String: Any] ?? [:]
    }

    private static func update(_ appID: String, _ body: (inout [String: Any]) -> Void) {
        var all = defaults.dictionary(forKey: "dockApps") ?? [:]
        var profile = all[appID] as? [String: Any] ?? [:]
        body(&profile)
        all[appID] = profile
        defaults.set(all, forKey: "dockApps")
    }

    private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }

    static var typingOptions: TypingOptions {
        TypingOptions(
            asciiMethod: asciiMethod, chineseMethod: chineseMethod, codePage: codePage, sendsReturn: sendsReturn)
    }
}
