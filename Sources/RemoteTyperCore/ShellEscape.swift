/// 把文字中的非 ASCII 字符改写成 bash 的 `$'\uXXXX'`，让整段命令只含英文字符。
///
/// 远程 Windows 只需转发英文按键，汉字由服务器上的 bash 还原，不经过远程输入法和代码页。
/// 相邻的引号串在 bash 中拼成同一个参数，所以按所在的引号分别处理：
///
/// 下表以「返回」为例，`\u8fd4\u56de` 简写为 `X`：
///
/// | 所在位置 | 改写为 |
/// | --- | --- |
/// | 引号外 | `$'X'` |
/// | 双引号内 | `"$'X'"`（先关闭双引号，再重新打开） |
/// | 单引号内 | `'$'X''` |
/// | `$'...'` 内 | `X` |
///
/// 只跟踪引号，不解析 `$( )`、反引号和 here-doc；这些结构中的中文按外层引号处理。
public enum ShellEscape {
    /// 文字中是否有需要改写的字符。
    public static func needsEscaping(_ text: String) -> Bool {
        text.unicodeScalars.contains { !$0.isASCII }
    }

    public static func escape(_ text: String) -> String {
        var output = ""
        var state = State.plain
        var run = ""  // 连续的非 ASCII 字符，遇到 ASCII 字符时一次写出
        let scalars = Array(text.unicodeScalars)
        var index = 0

        func flush() {
            guard !run.isEmpty else { return }
            let codes = run.unicodeScalars.map(code).joined()
            switch state {
            case .plain: output += "$'\(codes)'"
            case .double: output += "\"$'\(codes)'\""
            case .single: output += "'$'\(codes)''"
            case .ansi: output += codes
            }
            run = ""
        }

        while index < scalars.count {
            let scalar = scalars[index]
            guard scalar.isASCII else {
                run.unicodeScalars.append(scalar)
                index += 1
                continue
            }
            flush()
            let next = index + 1 < scalars.count ? scalars[index + 1] : nil
            output.unicodeScalars.append(scalar)
            index += 1
            switch (state, scalar) {
            case (.plain, "\\"):
                // 转义下一个字符。中文前的反斜杠可以去掉：引号外反斜杠加「返」就是「返」
                if let next, next.isASCII {
                    output.unicodeScalars.append(next)
                    index += 1
                } else if next != nil {
                    output.removeLast()
                }
            case (.ansi, "\\"):
                if let next, next.isASCII {
                    output.unicodeScalars.append(next)
                    index += 1
                } else if next != nil {
                    // 中文前的反斜杠在 $'...' 中原样保留；改写后后面跟着转义码，要写成两个反斜杠才保持原样
                    output += "\\"
                }
            case (.double, "\\"):
                // 双引号内只有 $ ` " \ 和换行前的反斜杠是转义，其他情况反斜杠原样保留
                if let next, "$`\"\\\n".unicodeScalars.contains(next) {
                    output.unicodeScalars.append(next)
                    index += 1
                } else if let next, !next.isASCII {
                    // 后面要先关闭双引号，单个反斜杠会把引号转义掉，写成两个反斜杠
                    output += "\\"
                }
            case (.plain, "'"): state = .single
            case (.plain, "\""): state = .double
            case (.plain, "$") where next == "'":
                output += "'"
                index += 1
                state = .ansi
            case (.single, "'"), (.ansi, "'"): state = .plain
            case (.double, "\""): state = .plain
            default: break
            }
        }
        flush()
        return output
    }

    private enum State {
        case plain, single, double
        /// `$'...'` 之内。
        case ansi
    }

    private static func code(_ scalar: Unicode.Scalar) -> String {
        let hex = String(scalar.value, radix: 16)
        return scalar.value <= 0xFFFF
            ? "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            : "\\U" + String(repeating: "0", count: 8 - hex.count) + hex
    }
}
