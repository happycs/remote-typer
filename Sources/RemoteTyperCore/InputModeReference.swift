import Foundation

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
public struct GrayImage: Equatable, Sendable, Codable {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height)
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    private enum CodingKeys: String, CodingKey {
        case width, height, pixels
    }

    /// 像素存成一段二进制数据，比逐个数字小得多。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        width = try container.decode(Int.self, forKey: .width)
        height = try container.decode(Int.self, forKey: .height)
        pixels = [UInt8](try container.decode(Data.self, forKey: .pixels))
        guard width > 0, height > 0, pixels.count == width * height else {
            throw DecodingError.dataCorruptedError(
                forKey: .pixels, in: container, debugDescription: "像素数与尺寸不符")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(width, forKey: .width)
        try container.encode(height, forKey: .height)
        try container.encode(Data(pixels), forKey: .pixels)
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
        /// 与英文、中文参考图在最吻合位置的平均差值；截图比参考图小时为 nil。
        public let englishDifference: Double?
        public let chineseDifference: Double?

        public init(mode: DetectedInputMode, englishDifference: Double?, chineseDifference: Double?) {
            self.mode = mode
            self.englishDifference = englishDifference
            self.chineseDifference = chineseDifference
        }
    }

    public let english: GrayImage
    public let chinese: GrayImage

    /// 当前图与参考图的差值超过这个值，就认为图标区域已经不是那个图标了。
    static let maximumDifference = 30.0
    /// 识别时在图标四周多截的宽度（点）。图标只有十几个点，远程画面偏一个像素，固定位置比对就认不出了，
    /// 所以多截一圈，在其中找最吻合的位置。
    public static let searchMargin = 4

    public init(english: GrayImage, chinese: GrayImage) {
        self.english = english
        self.chinese = chinese
    }

    /// - Parameter current: 图标所在区域的截图，可以比参考图大（四周多截 `searchMargin`）。
    /// - Returns: 识别结果和与两张参考图的差值。
    public func classify(_ current: GrayImage) -> Result {
        let toEnglish = Self.bestDifference(english, in: current)
        let toChinese = Self.bestDifference(chinese, in: current)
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

    /// 把参考图在截图里逐个位置对齐，返回最小的平均差值。截图比参考图小时返回 nil。
    static func bestDifference(_ reference: GrayImage, in image: GrayImage) -> Double? {
        guard image.width >= reference.width, image.height >= reference.height, !reference.pixels.isEmpty else {
            return nil
        }
        var best = Int.max
        for top in 0...(image.height - reference.height) {
            for left in 0...(image.width - reference.width) {
                var sum = 0
                for row in 0..<reference.height {
                    let source = (top + row) * image.width + left
                    let target = row * reference.width
                    for column in 0..<reference.width {
                        sum += abs(Int(image.pixels[source + column]) - Int(reference.pixels[target + column]))
                    }
                    if sum >= best { break }
                }
                best = min(best, sum)
            }
        }
        return Double(best) / Double(reference.pixels.count)
    }
}
