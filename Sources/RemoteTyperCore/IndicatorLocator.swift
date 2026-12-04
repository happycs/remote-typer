/// 图中的矩形区域，单位为像素，左上角为原点。
public struct PixelRect: Equatable, Sendable {
    public let x: Int
    public let y: Int
    public let width: Int
    public let height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

extension GrayImage {
    /// 截出其中一块。区域超出图片时返回 nil。
    public func cropped(to rect: PixelRect) -> GrayImage? {
        guard rect.x >= 0, rect.y >= 0, rect.width > 0, rect.height > 0, rect.x + rect.width <= width,
            rect.y + rect.height <= height
        else {
            return nil
        }
        var result: [UInt8] = []
        result.reserveCapacity(rect.width * rect.height)
        for row in rect.y..<(rect.y + rect.height) {
            let start = row * width + rect.x
            result.append(contentsOf: pixels[start..<(start + rect.width)])
        }
        return GrayImage(width: rect.width, height: rect.height, pixels: result)
    }
}

/// 自动找远程的「中/英」图标：按一次切换键、再按一次切回，对比三个状态的截图。
///
/// 图标上的像素满足三条：每个状态内部不动（排除光标闪烁、视频噪点），切换后变了，切回后又恢复
/// （排除时钟走动、切换时弹出的提示）。这些像素连成的最大一块就是图标。
public enum IndicatorLocator {
    /// 状态内各帧的差别不超过这个值，才算不动。
    static let stableTolerance = 24
    /// 切换前后至少差这么多，才算变了。
    static let changeThreshold = 48
    /// 相距不超过这么多点的变化点算同一块（同一个字的笔画之间有空隙）。
    static let joinDistance = 6
    /// 图标的最大边长（点）。更大的变化区域不是图标。
    static let maximumSide = 96
    /// 结果四周留出的边距（点）。
    static let padding = 2

    /// - Parameters:
    ///   - states: 切换前、切换后、切回后三个状态，每个状态至少一帧，所有帧尺寸相同。
    ///   - scale: 每个点的像素数（Retina 屏为 2），上面以点为单位的距离按它换算。
    /// - Returns: 图标所在的区域（像素）；没有变化、变化太大，或有多处在变分不清时返回 nil。
    public static func locate(_ states: [[GrayImage]], scale: Int = 1) -> PixelRect? {
        guard states.count == 3, let first = states.first?.first,
            states.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.width == first.width && $0.height == first.height } })
        else {
            return nil
        }
        let width = first.width
        let height = first.height
        let summaries = states.map(summarize)
        var changed: [Int] = []
        for index in 0..<(width * height) {
            guard summaries.allSatisfy({ $0.isStable[index] }) else { continue }
            let before = Int(summaries[0].value[index])
            let toggled = Int(summaries[1].value[index])
            let restored = Int(summaries[2].value[index])
            if abs(before - toggled) >= changeThreshold, abs(restored - toggled) >= changeThreshold,
                abs(before - restored) <= stableTolerance
            {
                changed.append(index)
            }
        }
        // 最大一块要占全部变化的三分之二以上，否则有别的东西也在变，分不清哪个是图标
        guard let group = largestGroup(changed, width: width, distance: joinDistance * scale),
            group.count * 3 >= changed.count * 2
        else {
            return nil
        }
        var minX = width
        var minY = height
        var maxX = 0
        var maxY = 0
        for index in group {
            minX = min(minX, index % width)
            maxX = max(maxX, index % width)
            minY = min(minY, index / width)
            maxY = max(maxY, index / width)
        }
        let side = maximumSide * scale
        guard group.count >= 4 * scale * scale, maxX - minX < side, maxY - minY < side else { return nil }
        let pad = padding * scale
        let left = max(0, minX - pad)
        let top = max(0, minY - pad)
        return PixelRect(
            x: left, y: top, width: min(width, maxX + pad + 1) - left, height: min(height, maxY + pad + 1) - top)
    }

    /// 一个状态的各帧：每个像素取第一帧的值，并记下各帧之间是否不动。
    private static func summarize(_ frames: [GrayImage]) -> (value: [UInt8], isStable: [Bool]) {
        let value = frames[0].pixels
        var low = value
        var high = value
        for frame in frames.dropFirst() {
            for index in value.indices {
                let pixel = frame.pixels[index]
                if pixel < low[index] { low[index] = pixel }
                if pixel > high[index] { high[index] = pixel }
            }
        }
        let isStable = value.indices.map { Int(high[$0]) - Int(low[$0]) <= stableTolerance }
        return (value, isStable)
    }

    /// 把相距不超过 `joinDistance` 像素的点归成一块，返回点数最多的一块。
    private static func largestGroup(_ points: [Int], width: Int, distance joinDistance: Int) -> [Int]? {
        guard !points.isEmpty else { return nil }
        // 变化点通常只有几百到几千个，按行窗口比较
        guard points.count <= 40_000 else { return nil }
        var parent = Array(points.indices)
        func root(_ item: Int) -> Int {
            var item = item
            while parent[item] != item {
                parent[item] = parent[parent[item]]
                item = parent[item]
            }
            return item
        }
        // 点按行排列：只需和行号相差不超过 joinDistance 的点比较
        var start = 0
        for current in points.indices {
            let x = points[current] % width
            let y = points[current] / width
            while points[start] / width < y - joinDistance { start += 1 }
            for other in start..<current where abs(points[other] % width - x) <= joinDistance {
                let a = root(current)
                let b = root(other)
                if a != b { parent[a] = b }
            }
        }
        var groups: [Int: [Int]] = [:]
        for item in points.indices { groups[root(item), default: []].append(points[item]) }
        return groups.values.max { $0.count < $1.count }
    }
}
