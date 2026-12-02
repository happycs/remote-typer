import Testing

@testable import RemoteTyperCore

/// 期望值的写法同 `ShellEscapeTests`：`{4e2d}` 表示反斜杠加 u 的 4 位转义，`BSLASH` 表示一个反斜杠。
@Suite("PowerShell 命令")
struct PowerShellEscapeTests {
    @Test(
        "转义字符串中的字符",
        arguments: [
            ("中文", "{4e2d}{6587}"),
            ("it's", "it''s"),
            ("aBSLASHb", "aBSLASHBSLASHb"),
            ("a\nb\tc", "aBSLASHnbBSLASHtc"),
            ("😀", "{d83d}{de00}"),
            ("$x \"y\"", "$x \"y\""),
        ])
    func escapes(input: String, expected: String) {
        #expect(PowerShellEscape.escape(Self.expand(input)) == Self.expand(expected))
    }

    @Test("整条命令：显示并复制")
    func command() {
        #expect(
            PowerShellEscape.command(for: "中") == Self.expand("$t = [regex]::Unescape('{4e2d}'); Set-Clipboard $t; $t"))
    }

    /// 按 PowerShell 单引号规则和 `Regex.Unescape` 还原，结果必须等于原文。
    @Test(
        "还原后与原文相同",
        arguments: [
            "grep -ahE \"type:summary,.*msgId:2484,.*(END,result|返回结果)\" roleLog.log* | tail -4",
            "it's 中文 BSLASHd+ 😀\n第二行\t制表",
        ])
    func roundTrip(text: String) {
        let text = Self.expand(text)
        let escaped = PowerShellEscape.escape(text)
        let asciiOnly = escaped.unicodeScalars.allSatisfy { $0.isASCII }
        #expect(asciiOnly)
        #expect(Self.unescape(escaped.replacingOccurrences(of: "''", with: "'")) == text)
    }

    @Test("PowerShell 方式下换行包进命令，不要求打开回车")
    func newlineInsideCommand() throws {
        let options = TypingOptions(
            asciiMethod: .keyCode, chineseMethod: .powerShell, codePage: .simplifiedChinese, sendsReturn: false)
        let plan = try TypingPlan(text: "第一行\n第二行", options: options)
        #expect(plan.typedText.hasPrefix("$t = [regex]::Unescape('"))
        #expect(!plan.typedText.contains("\n"))
        let plain = try TypingPlan(text: "ls -l", options: options)
        #expect(plain.typedText == "ls -l")
    }

    private static func expand(_ text: String) -> String {
        let backslash = String(UnicodeScalar(92))
        return text.replacingOccurrences(of: "BSLASH", with: backslash)
            .replacing(#/\{([0-9a-f]{4})\}/#) { backslash + "u" + $0.output.1 }
    }

    /// `Regex.Unescape` 中本类型会用到的部分：两个反斜杠、n、t 和 4 位 u 转义（按 UTF-16）。
    private static func unescape(_ text: String) -> String {
        var units: [UInt16] = []
        var scalars = Array(text.unicodeScalars)[...]
        while let scalar = scalars.popFirst() {
            guard scalar == "\\", let next = scalars.popFirst() else {
                units += String(scalar).utf16
                continue
            }
            switch next {
            case "n": units.append(10)
            case "t": units.append(9)
            case "u":
                let hex = String(String.UnicodeScalarView(scalars.prefix(4)))
                scalars = scalars.dropFirst(4)
                units.append(UInt16(hex, radix: 16) ?? 0)
            default: units += String(next).utf16
            }
        }
        return String(decoding: units, as: UTF16.self)
    }
}
