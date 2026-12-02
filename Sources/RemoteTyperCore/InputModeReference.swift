/// 使用者指定的远程输入法状态。
public enum RemoteInputMode: Int, Sendable, CaseIterable {
    /// 发送前截图识别。
    case auto = 0
    /// 远程已是英文，直接发送。
    case english = 1
    /// 远程是中文：发送前按一次切换键，然后改为英文。
    case chinese = 2
}

/// 远程切换中英文的按键。
public enum ToggleKey: Int, Sendable, CaseIterable {
    case shift = 0
    case controlSpace = 1
}

/// 灰度图，每个像素一个字节。
public struct GrayImage: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height)
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    /// 与另一张图逐像素差值的平均值，0～255。尺寸不同（如窗口缩放后）返回 nil。
    public func meanDifference(to other: GrayImage) -> Double? {
        guard other.width == width, other.height == height, !pixels.isEmpty else { return nil }
        var sum = 0
        for index in pixels.indices { sum += abs(Int(pixels[index]) - Int(other.pixels[index])) }
        return Double(sum) / Double(pixels.count)
    }
}

/// 识别结果。
public enum DetectedInputMode: Sendable {
    case english
    case chinese
    /// 两张参考图都不像，或差别太小分不出。
    case unknown
}

/// 远程任务栏「中/英」图标的两张参考图，用来判断当前状态。
public struct InputModeReference: Sendable {
    public struct Result: Sendable {
        public let mode: DetectedInputMode
        /// 与英文、中文参考图的平均差值；尺寸不符时为 nil。
        public let englishDifference: Double?
        public let chineseDifference: Double?
    }

    public let english: GrayImage
    public let chinese: GrayImage

    /// 当前图与参考图的差值超过这个值，就认为图标区域已经不是那个图标了。
    static let maximumDifference = 30.0

    public init(english: GrayImage, chinese: GrayImage) {
        self.english = english
        self.chinese = chinese
    }

    public func classify(_ current: GrayImage) -> Result {
        let toEnglish = current.meanDifference(to: english)
        let toChinese = current.meanDifference(to: chinese)
        guard let e = toEnglish, let c = toChinese else {
            return Result(mode: .unknown, englishDifference: toEnglish, chineseDifference: toChinese)
        }
        // 当前图要明显更接近其中一张。两张参考图本身差得越多，要求的差距越大，避免压缩噪点导致误判
        let referenceGap = english.meanDifference(to: chinese) ?? 0
        let mode: DetectedInputMode =
            if min(e, c) > Self.maximumDifference || abs(e - c) < max(3, referenceGap * 0.3) {
                .unknown
            } else {
                e < c ? .english : .chinese
            }
        return Result(mode: mode, englishDifference: e, chineseDifference: c)
    }
}
