/// 英文和符号的发送方式。
public enum AsciiMethod: Int, Sendable, CaseIterable {
    /// 和真实按键一样，受远程输入法影响。
    case keyCode = 0
    /// Alt 加小键盘，不受远程输入法影响，但每个字符要按 4～6 个键。
    case altCode = 1
}

/// 中文的发送方式。UU 远程只转发键码、不转发 Unicode 字符，汉字要换成按键能打出的形式。
public enum ChineseMethod: Int, Sendable, CaseIterable {
    /// 改写成 bash 的 `$'\uXXXX'`，只用于在 shell 中执行的命令。见 `ShellEscape`。
    case shellEscape = 0
    /// Alt 加小键盘输入代码页编号。实测 Notepad++、Chrome 中只得到「?」，见 ADR 0003。
    case altCode = 1
    /// 不发送中文，遇到中文就提示。
    case none = 2
    /// 包成 PowerShell 命令，在远程 Windows 上显示并放进剪贴板，用于 Windows 程序。见 `PowerShellEscape`。
    case powerShell = 3
}

public struct TypingOptions: Equatable, Sendable {
    public var asciiMethod: AsciiMethod
    public var chineseMethod: ChineseMethod
    public var codePage: CodePage
    /// 换行时按回车。关闭时文字里有换行就拒绝发送，避免命令被直接执行。
    public var sendsReturn: Bool

    public init(asciiMethod: AsciiMethod, chineseMethod: ChineseMethod, codePage: CodePage, sendsReturn: Bool) {
        self.asciiMethod = asciiMethod
        self.chineseMethod = chineseMethod
        self.codePage = codePage
        self.sendsReturn = sendsReturn
    }
}

/// 一个字符要发送的按键。
public enum Keystroke: Equatable, Sendable {
    case key(KeyMap.Key)
    case altCode(Int)
}

public enum TypingPlanError: Error, Equatable, Sendable {
    case empty
    /// 有换行但没有打开「换行时按回车」。
    case containsNewline
    /// 当前发送方式下打不出的字符，按首次出现的顺序排列，不重复。
    case unsupported([Character])
}

/// 要发送的文字，逐字符确定发送方式。
public struct TypingPlan: Equatable, Sendable {
    public struct Step: Equatable, Sendable {
        public let character: Character
        public let keystroke: Keystroke
    }

    public let steps: [Step]

    /// 实际输入的文字。中文改写成转义时与原文不同，发送前给用户核对。
    public var typedText: String { String(steps.map(\.character)) }

    /// 是否有按真实键码发送的字母或符号。有的话，发送前远程输入法必须是英文，否则会变成拼音。
    public var needsEnglishInput: Bool {
        steps.contains { step in
            guard case .key = step.keystroke else { return false }
            return step.character != "\n" && step.character != "\t"
        }
    }

    public init(text: String, options: TypingOptions) throws(TypingPlanError) {
        var text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        while text.hasSuffix("\n") { text.removeLast() }
        guard !text.isEmpty else { throw .empty }
        switch options.chineseMethod {
        case .powerShell where PowerShellEscape.needsWrapping(text):
            // 换行包在命令里，不会按回车，不受「换行时按回车」限制
            text = PowerShellEscape.command(for: text)
        default:
            if !options.sendsReturn && text.contains("\n") { throw .containsNewline }
            if options.chineseMethod == .shellEscape { text = ShellEscape.escape(text) }
        }

        var steps: [Step] = []
        var unsupported: [Character] = []
        for character in text {
            guard let keystroke = Self.keystroke(for: character, options: options) else {
                if !unsupported.contains(character) { unsupported.append(character) }
                continue
            }
            steps.append(Step(character: character, keystroke: keystroke))
        }
        guard unsupported.isEmpty else { throw .unsupported(unsupported) }
        self.steps = steps
    }

    private static func keystroke(for character: Character, options: TypingOptions) -> Keystroke? {
        // 回车和 Tab 一律发真实按键
        if character == "\n" || character == "\t" {
            return KeyMap.key(for: character).map(Keystroke.key)
        }
        if let key = KeyMap.key(for: character) {
            switch options.asciiMethod {
            case .keyCode: return .key(key)
            case .altCode: return AltCode.value(for: character, codePage: options.codePage).map(Keystroke.altCode)
            }
        }
        switch options.chineseMethod {
        // 改写后不会再有非 ASCII 字符；仍剩下的是 KeyMap 中没有的控制字符
        case .shellEscape, .powerShell: return nil
        case .altCode: return AltCode.value(for: character, codePage: options.codePage).map(Keystroke.altCode)
        case .none: return nil
        }
    }
}
