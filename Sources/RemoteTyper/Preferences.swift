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

    static var typingOptions: TypingOptions {
        TypingOptions(
            asciiMethod: asciiMethod, chineseMethod: chineseMethod, codePage: codePage, sendsReturn: sendsReturn)
    }
}
