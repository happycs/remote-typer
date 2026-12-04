import Foundation
import Testing

@testable import RemoteTyperCore

@Suite("自动找图标")
struct IndicatorLocatorTests {
    static let width = 200
    static let height = 120

    /// 深色背景上画几块亮色矩形。
    func frame(_ boxes: [(PixelRect, UInt8)]) -> GrayImage {
        var pixels = [UInt8](repeating: 30, count: Self.width * Self.height)
        for (rect, value) in boxes {
            for y in rect.y..<(rect.y + rect.height) {
                for x in rect.x..<(rect.x + rect.width) { pixels[y * Self.width + x] = value }
            }
        }
        return GrayImage(width: Self.width, height: Self.height, pixels: pixels)
    }

    /// 图标：英文时是一个竖条，中文时是一个方块，大致位置相同。
    let english = (PixelRect(x: 170, y: 100, width: 4, height: 10), UInt8(230))
    let chinese = (PixelRect(x: 166, y: 100, width: 12, height: 10), UInt8(230))
    let cursor = PixelRect(x: 20, y: 20, width: 6, height: 12)
    let clock = PixelRect(x: 185, y: 100, width: 8, height: 10)

    @Test("找到切换后变了、切回后恢复的区域")
    func locatesIndicator() {
        let states = [[frame([english])], [frame([chinese])], [frame([english])]]
        #expect(IndicatorLocator.locate(states) == PixelRect(x: 164, y: 98, width: 16, height: 14))
    }

    @Test("Retina 屏按两倍换算边距")
    func retina() {
        let states = [[frame([english])], [frame([chinese])], [frame([english])]]
        #expect(IndicatorLocator.locate(states, scale: 2) == PixelRect(x: 162, y: 96, width: 20, height: 18))
    }

    @Test("忽略状态内闪烁的光标")
    func ignoresBlinkingCursor() {
        let on = (cursor, UInt8(230))
        // 光标在每个状态内都闪过，但三个状态的第一帧恰好是「亮、灭、亮」，与图标的变化规律相同
        let states = [
            [frame([english, on]), frame([english])],
            [frame([chinese]), frame([chinese, on])],
            [frame([english, on]), frame([english])],
        ]
        #expect(IndicatorLocator.locate(states) == PixelRect(x: 164, y: 98, width: 16, height: 14))
    }

    @Test("忽略切回后没有恢复的变化，如时钟走动")
    func ignoresClock() {
        let before = (clock, UInt8(100))
        let after = (clock, UInt8(220))
        let states = [[frame([english, before])], [frame([chinese, after])], [frame([english, after])]]
        #expect(IndicatorLocator.locate(states) == PixelRect(x: 164, y: 98, width: 16, height: 14))
    }

    @Test("什么都没变时找不到")
    func nothingChanged() {
        let states = [[frame([english])], [frame([english])], [frame([english])]]
        #expect(IndicatorLocator.locate(states) == nil)
    }

    @Test("变化区域太大时不当作图标")
    func tooLarge() {
        let panel = (PixelRect(x: 0, y: 0, width: 150, height: 100), UInt8(230))
        let states = [[frame([])], [frame([panel])], [frame([])]]
        #expect(IndicatorLocator.locate(states) == nil)
    }

    @Test("两处变化差不多大时分不清，找不到")
    func ambiguous() {
        let other = (PixelRect(x: 20, y: 20, width: 12, height: 10), UInt8(230))
        let states = [[frame([english])], [frame([chinese, other])], [frame([english])]]
        #expect(IndicatorLocator.locate(states) == nil)
    }

    @Test("截出一块")
    func crop() throws {
        let image = frame([english])
        let piece = try #require(image.cropped(to: PixelRect(x: 169, y: 100, width: 3, height: 2)))
        #expect(piece.pixels == [30, 230, 230, 30, 230, 230])
        #expect(image.cropped(to: PixelRect(x: 199, y: 0, width: 2, height: 1)) == nil)
    }

    @Test("灰度图存取后不变")
    func codable() throws {
        let image = frame([english]).cropped(to: PixelRect(x: 160, y: 95, width: 20, height: 20))
        let data = try JSONEncoder().encode(image)
        #expect(try JSONDecoder().decode(GrayImage.self, from: data) == image)
    }
}
