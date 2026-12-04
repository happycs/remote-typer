import AppKit
import RemoteTyperCore

/// 自动校准：在目标窗口里按两次切换键（切过去再切回来），对比截图找出中/英图标，并截下两种状态的图标。
/// 结束时远程回到原来的状态。目标须已在前台。
enum AutoCalibration {
    enum Failure: Error {
        case cancelled
        case focusLost
        /// 整个窗口里找不到图标，需要使用者框一下大概位置。
        case notFound
        /// 按了切换键，图标没有变化。
        case unchanged
        /// 找到的区域截图前后对不上。
        case unstable
    }

    struct Found {
        /// 相对窗口左上角的区域，单位为点。
        let region: CGRect
        /// 远程现在（也就是校准开始前）的状态下的图标。
        let current: GrayImage
        /// 切换后另一种状态下的图标。
        let other: GrayImage
    }

    /// 调试用：记下每一步的结果和截图，见 `SelfTest`。平时为 nil，什么也不写。
    static var trace: ((String, GrayImage?) -> Void)?

    /// 每个状态截几帧、间隔多久：要跨过光标闪烁的半个周期（Windows 默认 530 毫秒）。
    private static let framesPerState = 4
    private static let frameInterval = Duration.milliseconds(250)

    /// - Parameters:
    ///   - windowID: 目标窗口。
    ///   - area: 相对窗口左上角的查找范围：整个窗口，或使用者框的区域。
    ///   - usesWholeArea: 在范围里找不到图标时，是否把整个范围当作图标（使用者框过时）。
    ///   - toggleKey: 远程的中英文切换键。
    ///   - settle: 按切换键后等画面刷新的时间。
    ///   - isTargetFrontmost: 目标是否还在前台；不在时停止，免得按键发到别的 App。
    /// - Returns: 图标位置和两种状态的图标。
    /// - Throws: `Failure`，或截图失败时的系统错误。
    static func run(
        windowID: CGWindowID, area: CGRect, usesWholeArea: Bool, toggleKey: ToggleKey, settle: Duration,
        isTargetFrontmost: () -> Bool
    ) async throws -> Found {
        let area = area.integral
        let states = try await captureStates(
            windowID: windowID, area: area, toggleKey: toggleKey, settle: settle, isTargetFrontmost: isTargetFrontmost)
        guard let first = states[0].first, area.width > 0 else { throw Failure.notFound }
        let scale = max(1, Int((Double(first.width) / Double(area.width)).rounded()))
        trace?("area \(area) frame \(first.width)x\(first.height) scale \(scale)", nil)
        if trace != nil {
            // 只记右下角，不记整个窗口
            let corner = PixelRect(
                x: first.width * 3 / 5, y: first.height * 7 / 8, width: first.width * 2 / 5, height: first.height / 8)
            for (index, state) in states.enumerated() {
                for (frame, image) in state.enumerated() {
                    trace?("state\(index)-frame\(frame)", image.cropped(to: corner))
                }
            }
        }
        let located = await Task.detached { locate(states, preferTaskbar: !usesWholeArea, scale: scale) }.value
        trace?("located \(String(describing: located))", nil)
        let rect: PixelRect
        if let located {
            rect = aligned(located, scale: scale, width: first.width, height: first.height)
        } else if usesWholeArea {
            rect = PixelRect(x: 0, y: 0, width: first.width, height: first.height)
        } else {
            throw Failure.notFound
        }
        // 切回后的状态就是现在的状态
        guard let current = states[2].last?.cropped(to: rect), let other = states[1].last?.cropped(to: rect) else {
            throw Failure.notFound
        }
        trace?("current", current)
        trace?("other", other)
        trace?("aligned \(rect) gap \(String(describing: current.meanDifference(to: other)))", nil)
        guard (current.meanDifference(to: other) ?? 0) >= 4 else { throw Failure.unchanged }
        let points = CGFloat(scale)
        let region = CGRect(
            x: area.minX + CGFloat(rect.x) / points, y: area.minY + CGFloat(rect.y) / points,
            width: CGFloat(rect.width) / points, height: CGFloat(rect.height) / points)
        // 单独截这一块核对一次：识别时就是这样截的，应当认出是现在的状态，而且几乎一样
        let check = try await ScreenCapture.captureIndicator(windowID: windowID, region: region)
        let result = InputModeReference(english: current, chinese: other).classify(check)
        trace?("check", check)
        trace?(
            "region \(region) check \(result.mode) toCurrent \(String(describing: result.englishDifference)) "
                + "toOther \(String(describing: result.chineseDifference))", nil)
        guard result.mode == .english, (result.englishDifference ?? .infinity) <= 12 else { throw Failure.unstable }
        return Found(region: region, current: current, other: other)
    }

    /// 把像素区域向外扩到整点，换算成点后仍是整数，单独截这一块时与整窗截图的像素完全对齐。
    private static func aligned(_ rect: PixelRect, scale: Int, width: Int, height: Int) -> PixelRect {
        let left = rect.x / scale * scale
        let top = rect.y / scale * scale
        let right = min(width, (rect.x + rect.width + scale - 1) / scale * scale)
        let bottom = min(height, (rect.y + rect.height + scale - 1) / scale * scale)
        return PixelRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// 先在右下角的任务栏里找（Windows 的中/英图标都在这里），找不到再找整个窗口。
    /// 只看右下角时，远程桌面中间的光标闪烁、内容变化都不会干扰。
    private nonisolated static func locate(_ states: [[GrayImage]], preferTaskbar: Bool, scale: Int) -> PixelRect? {
        guard preferTaskbar, let first = states.first?.first else {
            return IndicatorLocator.locate(states, scale: scale)
        }
        let height = min(first.height, max(60 * scale, first.height / 8))
        let taskbar = PixelRect(
            x: first.width * 2 / 5, y: first.height - height, width: first.width - first.width * 2 / 5, height: height)
        let cropped = states.map { $0.compactMap { $0.cropped(to: taskbar) } }
        if let found = IndicatorLocator.locate(cropped, scale: scale) {
            return PixelRect(x: taskbar.x + found.x, y: taskbar.y + found.y, width: found.width, height: found.height)
        }
        return IndicatorLocator.locate(states, scale: scale)
    }

    /// 截切换前、切换后、切回后三个状态。出错时如已切过去，就切回来。
    private static func captureStates(
        windowID: CGWindowID, area: CGRect, toggleKey: ToggleKey, settle: Duration, isTargetFrontmost: () -> Bool
    ) async throws -> [[GrayImage]] {
        func check() throws {
            if KeySender.isEscapePressed { throw Failure.cancelled }
            if !isTargetFrontmost() { throw Failure.focusLost }
        }
        func frames() async throws -> [GrayImage] {
            var result: [GrayImage] = []
            for index in 0..<framesPerState {
                if index > 0 { try await Task.sleep(for: frameInterval) }
                try check()
                result.append(try await ScreenCapture.capture(windowID: windowID, region: area))
            }
            return result
        }

        let before = try await frames()
        try check()
        KeySender.toggle(toggleKey)
        let toggled: [GrayImage]
        do {
            try await Task.sleep(for: settle)
            toggled = try await frames()
        } catch {
            // 目标已不在前台时不按，免得发到别的 App
            if isTargetFrontmost() { KeySender.toggle(toggleKey) }
            throw error
        }
        try check()
        KeySender.toggle(toggleKey)
        try await Task.sleep(for: settle)
        let restored = try await frames()
        return [before, toggled, restored]
    }
}
