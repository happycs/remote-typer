/// 把文字包成一行只含英文字符的 PowerShell 命令：执行后显示还原的文字，并放进 Windows 剪贴板。
///
/// 用于在远程 Windows 上输入中文：先在 PowerShell 窗口中输入这行命令并回车，再到目标程序中粘贴，
/// 或在 PowerShell 窗口中选中显示的文字复制。命令形如：
///
///     $t = [regex]::Unescape('...'); Set-Clipboard $t; $t
///
/// 单引号字符串中只有 `'` 需要转义（写成两个）；`[regex]::Unescape` 再把反斜杠转义还原：
/// 非 ASCII 字符写成 `\uXXXX`（按 UTF-16，emoji 是两个），反斜杠写成两个，换行和 Tab 写成 `\n`、`\t`。
/// Windows PowerShell 5.1（Windows 10 自带）就有 `Set-Clipboard`。
public enum PowerShellEscape {
    /// 是否需要包成命令：有非 ASCII 字符，或有换行、Tab（直接输入时换行会执行命令，Tab 会触发补全）。
    public static func needsWrapping(_ text: String) -> Bool {
        text.unicodeScalars.contains { !$0.isASCII || $0 == "\n" || $0 == "\t" }
    }

    public static func command(for text: String) -> String {
        "$t = [regex]::Unescape('\(escape(text))'); Set-Clipboard $t; $t"
    }

    static func escape(_ text: String) -> String {
        var output = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "'": output += "''"
            case "\\": output += "\\\\"
            case "\n": output += "\\n"
            case "\t": output += "\\t"
            case _ where scalar.isASCII: output.unicodeScalars.append(scalar)
            default:
                for unit in String(scalar).utf16 {
                    let hex = String(unit, radix: 16)
                    output += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                }
            }
        }
        return output
    }
}
