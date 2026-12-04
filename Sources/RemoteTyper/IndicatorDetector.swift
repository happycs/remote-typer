import CoreGraphics
import RemoteTyperCore

/// 发送前识别远程的中/英：先和两张参考图比；都对不上时，读图标附近的文字。
nonisolated enum IndicatorDetector {
    struct Outcome {
        let result: InputModeReference.Result
        /// 图标附近截下的图，只在调试时用。
        let image: GrayImage
        /// 参考图对不上、改读文字时截的更宽的一块；没读时为 nil。
        let wideImage: GrayImage?
    }

    /// 参考图对不上时向左右多截的宽度（点）：ENG 等语言标志比中/英图标宽，位置也可能挪了一点。
    private static let wideMargin: CGFloat = 40

    static func detect(windowID: CGWindowID, calibration: Calibration) async throws -> Outcome {
        let image = try await ScreenCapture.captureIndicator(windowID: windowID, region: calibration.region)
        let result = calibration.reference.classify(image)
        guard result.mode == .unknown else { return Outcome(result: result, image: image, wideImage: nil) }
        // 右下角显示 ENG：远程用的是英文键盘，没有中文输入法，中/英图标也就不见了，打字就是英文
        let wide = try await ScreenCapture.captureIndicator(
            windowID: windowID, region: calibration.region.insetBy(dx: -wideMargin, dy: -2))
        guard IndicatorReader.showsEnglishLayout(wide) else {
            return Outcome(result: result, image: image, wideImage: wide)
        }
        return Outcome(
            result: InputModeReference.Result(
                mode: .english, englishDifference: result.englishDifference,
                chineseDifference: result.chineseDifference),
            image: image, wideImage: wide)
    }
}
