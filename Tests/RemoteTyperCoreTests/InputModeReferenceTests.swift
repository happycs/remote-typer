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
}
