import Foundation
import RemoteTyperCore

/// 远程「中/英」图标的位置和两张参考图。只保存在内存里，退出后要重新校准。
final class Calibration {
    /// 相对目标窗口左上角的区域，单位为点。窗口挪动后仍然有效。
    private(set) var region: CGRect?
    private(set) var english: GrayImage?
    private(set) var chinese: GrayImage?

    var reference: InputModeReference? {
        guard let english, let chinese else { return nil }
        return InputModeReference(english: english, chinese: chinese)
    }

    var isComplete: Bool { region != nil && reference != nil }

    func setRegion(_ region: CGRect) {
        self.region = region
        english = nil
        chinese = nil
    }

    func record(_ image: GrayImage, english isEnglish: Bool) {
        if isEnglish { english = image } else { chinese = image }
    }

    func reset() {
        region = nil
        english = nil
        chinese = nil
    }
}
