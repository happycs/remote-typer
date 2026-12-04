import Testing

@testable import RemoteTyperCore

@Suite("输入法图标识别")
struct InputModeReferenceTests {
    func image(_ value: UInt8, noise: [Int: UInt8] = [:]) -> GrayImage {
        var pixels = [UInt8](repeating: value, count: 100)
        for (index, v) in noise { pixels[index] = v }
        return GrayImage(width: 10, height: 10, pixels: pixels)
    }

    var reference: InputModeReference {
        // 英文图标偏暗，中文图标偏亮
        InputModeReference(english: image(40), chinese: image(140))
    }

    @Test("与参考图相同")
    func exactMatch() {
        #expect(reference.classify(image(40)).mode == .english)
        #expect(reference.classify(image(140)).mode == .chinese)
    }

    @Test("有压缩噪点时仍能识别")
    func noisyMatch() {
        #expect(reference.classify(image(45, noise: [0: 90, 1: 0])).mode == .english)
    }

    @Test("区域里已经不是图标时判为未知")
    func unrelatedImage() {
        #expect(reference.classify(image(255)).mode == .unknown)
    }

    @Test("介于两者之间时判为未知")
    func ambiguous() {
        #expect(reference.classify(image(90)).mode == .unknown)
    }

    @Test("尺寸不同时判为未知")
    func sizeMismatch() {
        let other = GrayImage(width: 5, height: 20, pixels: [UInt8](repeating: 40, count: 100))
        #expect(reference.classify(other).mode == .unknown)
    }

    /// 深色背景上一块亮色方块，方块在 (x, y)。
    func glyph(_ x: Int, _ y: Int, width: Int = 6, size: Int = 10) -> GrayImage {
        var pixels = [UInt8](repeating: 30, count: size * size)
        for row in y..<(y + 4) {
            for column in x..<(x + width) where column < size && row < size { pixels[row * size + column] = 220 }
        }
        return GrayImage(width: size, height: size, pixels: pixels)
    }

    @Test("截图偏了几个像素时，在四周多截的一圈里找到对齐的位置")
    func shifted() {
        // 英文图标窄、中文图标宽；当前截图四周各多截 4 像素，图标偏了 (1, 2)
        let reference = InputModeReference(english: glyph(2, 3, width: 3), chinese: glyph(2, 3, width: 6))
        var pixels = [UInt8](repeating: 30, count: 18 * 18)
        for row in (3 + 4 + 2)..<(3 + 4 + 2 + 4) {
            for column in (2 + 4 + 1)..<(2 + 4 + 1 + 6) { pixels[row * 18 + column] = 220 }
        }
        let current = GrayImage(width: 18, height: 18, pixels: pixels)
        let result = reference.classify(current)
        #expect(result.mode == .chinese)
        #expect(result.chineseDifference == 0)
    }
}
