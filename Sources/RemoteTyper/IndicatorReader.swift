import CoreGraphics
import RemoteTyperCore
import Vision

/// 读图标上的字，判断是中文还是英文状态。Windows 自带的微软拼音、五笔显示「中」「英」，
/// 有的输入法英文时显示「A」或「EN」。读不出时（图形图标）返回 nil，由使用者指认。
nonisolated enum IndicatorReader {
    /// 图标很小（十几个点），放大后文字识别才认得出。
    private static let scale = 8
    private static let margin = 4

    /// 判断两张图哪张是英文：一张读出来、另一张读不出时按另一种算；读不出或两张读成一样时返回 nil。
    /// - Returns: `current` 是否为英文。
    static func isEnglish(current: GrayImage, other: GrayImage) -> Bool? {
        switch (read(current), read(other)) {
        case (.english, .chinese), (.english, nil), (nil, .chinese): true
        case (.chinese, .english), (.chinese, nil), (nil, .english): false
        default: nil
        }
    }

    /// 任务栏上是否显示英文键盘的语言标志（ENG）。这时没有中文输入法，打字就是英文。
    static func showsEnglishLayout(_ image: GrayImage) -> Bool {
        let inverted = GrayImage(width: image.width, height: image.height, pixels: image.pixels.map { 255 - $0 })
        return [image, inverted].contains { candidate in
            texts(in: candidate, scale: 4).contains { ["ENG", "EN"].contains($0) }
        }
    }

    /// 原图读不出时再试反色：深底浅字和浅底深字的识别率不同。
    static func read(_ image: GrayImage) -> DetectedInputMode? {
        if let mode = recognize(image) { return mode }
        return recognize(GrayImage(width: image.width, height: image.height, pixels: image.pixels.map { 255 - $0 }))
    }

    private static func recognize(_ image: GrayImage) -> DetectedInputMode? {
        let text = texts(in: image, scale: scale).joined().trimmingCharacters(in: .whitespaces).uppercased()
        let english = text.contains("英") || ["A", "EN", "ENG"].contains(text)
        let chinese = text.contains("中")
        guard english != chinese else { return nil }
        return english ? .english : .chinese
    }

    /// 图中每段文字，去掉首尾空白并转成大写。
    private static func texts(in image: GrayImage, scale: Int) -> [String] {
        guard let cgImage = enlarged(image, scale: scale) else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: cgImage).perform([request])
        return (request.results ?? []).compactMap {
            $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespaces).uppercased()
        }
    }

    /// 放大并在四周补一圈边缘颜色，文字太贴边时识别不出。
    private static func enlarged(_ image: GrayImage, scale: Int) -> CGImage? {
        guard let source = image.cgImage else { return nil }
        let width = (image.width + margin * 2) * scale
        let height = (image.height + margin * 2) * scale
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else {
            return nil
        }
        let corner = CGFloat(image.pixels.first ?? 0) / 255
        context.setFillColor(gray: corner, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.draw(
            source,
            in: CGRect(
                x: margin * scale, y: margin * scale, width: image.width * scale, height: image.height * scale))
        return context.makeImage()
    }
}
