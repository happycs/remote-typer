import Testing

@testable import RemoteTyperCore

@Suite("键位映射")
struct KeyMapTests {
    @Test("小写字母不按 Shift，大写字母按 Shift，键码相同")
    func letters() {
        #expect(KeyMap.key(for: "a") == KeyMap.Key(code: 0, shift: false))
        #expect(KeyMap.key(for: "A") == KeyMap.Key(code: 0, shift: true))
    }

    @Test("上档符号与下档符号同一个键")
    func shiftedSymbols() {
        #expect(KeyMap.key(for: "|") == KeyMap.Key(code: 42, shift: true))
        #expect(KeyMap.key(for: "~") == KeyMap.Key(code: 50, shift: true))
        #expect(KeyMap.key(for: "\"") == KeyMap.Key(code: 39, shift: true))
    }

    @Test("美式键盘上的可打印字符都有键位")
    func coversPrintableAscii() {
        for scalar in 32...126 {
            let character = Character(Unicode.Scalar(UInt8(scalar)))
            #expect(KeyMap.key(for: character) != nil, "\(character)")
        }
    }

    @Test("中文和全角标点没有键位")
    func noChinese() {
        #expect(KeyMap.key(for: "中") == nil)
        #expect(KeyMap.key(for: "，") == nil)
    }
}

@Suite("Alt 编码")
struct AltCodeTests {
    @Test("简体按 GBK 编码")
    func simplified() {
        #expect(AltCode.value(for: "测", codePage: .simplifiedChinese) == 0xB2E2)
        #expect(AltCode.value(for: "，", codePage: .simplifiedChinese) == 0xA3AC)
    }

    @Test("英文字符是 ASCII 码")
    func ascii() {
        #expect(AltCode.value(for: "a", codePage: .simplifiedChinese) == 97)
    }

    @Test("代码页里没有的字符返回 nil")
    func unsupported() {
        #expect(AltCode.value(for: "😀", codePage: .simplifiedChinese) == nil)
    }
}
