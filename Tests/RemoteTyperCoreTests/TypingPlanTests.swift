import Testing

@testable import RemoteTyperCore

@Suite("发送计划")
struct TypingPlanTests {
    let options = TypingOptions(
        asciiMethod: .keyCode, chineseMethod: .altCode, codePage: .simplifiedChinese, sendsReturn: false)

    @Test("中英文混合：英文用键码，中文用 Alt 编码")
    func mixed() throws {
        let plan = try TypingPlan(text: "a测", options: options)
        #expect(plan.steps.map(\.keystroke) == [.key(KeyMap.Key(code: 0, shift: false)), .altCode(0xB2E2)])
        #expect(plan.needsEnglishInput)
    }

    @Test("只有中文时不要求远程是英文")
    func chineseOnly() throws {
        let plan = try TypingPlan(text: "测试", options: options)
        #expect(!plan.needsEnglishInput)
    }

    @Test("英文也用 Alt 编码时不要求远程是英文")
    func allAltCodes() throws {
        var options = options
        options.asciiMethod = .altCode
        let plan = try TypingPlan(text: "ls 测", options: options)
        #expect(!plan.needsEnglishInput)
        #expect(plan.steps.first?.keystroke == .altCode(108))
    }

    @Test("去掉末尾换行，统一换行符")
    func trimsTrailingNewlines() throws {
        let plan = try TypingPlan(text: "ls\r\n\n", options: options)
        #expect(plan.steps.map(\.character) == ["l", "s"])
    }

    @Test("有换行但没有打开回车时拒绝")
    func rejectsNewline() {
        #expect(throws: TypingPlanError.containsNewline) { try TypingPlan(text: "a\nb", options: options) }
    }

    @Test("打开回车后换行按回车键发送")
    func sendsReturn() throws {
        var options = options
        options.sendsReturn = true
        let plan = try TypingPlan(text: "a\nb", options: options)
        #expect(plan.steps[1].keystroke == .key(KeyMap.Key(code: KeyMap.returnKey, shift: false)))
    }

    @Test("列出不支持的字符，不重复")
    func listsUnsupported() {
        #expect(throws: TypingPlanError.unsupported(["😀"])) { try TypingPlan(text: "a😀b😀", options: options) }
    }

    @Test("不发送中文时，中文算作不支持")
    func chineseDisabled() {
        var options = options
        options.chineseMethod = .none
        #expect(throws: TypingPlanError.unsupported(["中"])) { try TypingPlan(text: "a中", options: options) }
    }

    @Test("转义方式：中文改写成英文字符，全部按键码发送")
    func shellEscape() throws {
        var options = options
        options.chineseMethod = .shellEscape
        let plan = try TypingPlan(text: "echo 中😀", options: options)
        #expect(plan.typedText == #"echo $'\u4e2d\U0001f600'"#)
        #expect(plan.steps.allSatisfy { if case .key = $0.keystroke { true } else { false } })
        #expect(plan.needsEnglishInput)
    }

    @Test("空文字")
    func empty() {
        #expect(throws: TypingPlanError.empty) { try TypingPlan(text: "\n", options: options) }
    }
}
