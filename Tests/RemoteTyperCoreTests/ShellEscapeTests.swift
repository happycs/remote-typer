import Foundation
import Testing

@testable import RemoteTyperCore

/// 期望值的写法：`{4e2d}` 表示 bash 的 4 位 Unicode 转义（反斜杠加 u），`{0001f600}` 表示 8 位转义（反斜杠加 U），
/// `BSLASH` 表示一个反斜杠。源码中不直接写这些转义，避免被编辑工具误还原成汉字。
@Suite("bash 转义")
struct ShellEscapeTests {
    @Test(
        "按所在的引号改写",
        arguments: [
            ("echo 中文", "echo $'{4e2d}{6587}'"),
            (#"grep "a|返回" x"#, #"grep "a|"$'{8fd4}{56de}'"" x"#),
            ("echo '返回'", "echo ''$'{8fd4}{56de}'''"),
            ("echo $'a返'", "echo $'a{8fd4}'"),
            ("echo BSLASH中", "echo $'{4e2d}'"),
            (#"echo "BSLASH中""#, #"echo "BSLASHBSLASH"$'{4e2d}'"""#),
            (#"echo $'BSLASH中'"#, #"echo $'BSLASHBSLASH{4e2d}'"#),
            ("echo 😀", "echo $'{0001f600}'"),
            ("ls -l", "ls -l"),
        ])
    func escapes(input: String, expected: String) {
        #expect(ShellEscape.escape(Self.expand(input)) == Self.expand(expected))
    }

    @Test("改写后只有 ASCII 字符")
    func asciiOnly() {
        let escaped = ShellEscape.escape(#"a "中" '文' $'字' 符，😀"#)
        #expect(!ShellEscape.needsEscaping(escaped))
    }

    /// 能执行 `\u` 转义的 shell。macOS 自带的 bash 是 3.2，不支持（要 4.2 以上），
    /// 有 Homebrew 的 bash 就用它，否则用 zsh：这里用到的引号规则两者相同。
    private static let shell = ["/opt/homebrew/bin/bash", "/usr/local/bin/bash", "/bin/zsh"].first {
        FileManager.default.isExecutableFile(atPath: $0)
    }

    /// 用真实的 shell 执行原文和改写后的命令，输出必须相同。
    @Test(
        "shell 执行结果与原文相同",
        .enabled(if: shell != nil),
        arguments: [
            #"printf '[%s]\n' 中文 "a 返回 b" '单引号 内' $'ansi 字' "转义BSLASH"引号" BSLASH中 x中y "😀" 全角，标点"#,
            #"printf '[%s]\n' "type:summary,.*msgId:2484,.*(END,result|返回结果)" 'a'"b"中'c'"#,
            // $'...' 中「反斜杠加汉字」bash 保留反斜杠、zsh 去掉，两者不同，只在上面的改写用例中按 bash 检查
            #"printf '[%s]\n' "反斜杠BSLASH字" '末尾中'"#,
        ])
    func roundTrip(command: String) throws {
        let command = Self.expand(command)
        let escaped = ShellEscape.escape(command)
        #expect(!ShellEscape.needsEscaping(escaped))
        let original = try bash(command)
        let result = try bash(escaped)
        #expect(result == original, "改写后：\(escaped)")
    }

    private static func expand(_ text: String) -> String {
        let backslash = String(UnicodeScalar(92))
        return text.replacingOccurrences(of: "BSLASH", with: backslash)
            .replacing(#/\{([0-9a-f]+)\}/#) { match in
                let hex = String(match.output.1)
                return backslash + (hex.count == 4 ? "u" : "U") + hex
            }
    }

    private func bash(_ command: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: Self.shell ?? "/bin/zsh")
        process.arguments = ["-c", command]
        process.environment = ["LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8"]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
