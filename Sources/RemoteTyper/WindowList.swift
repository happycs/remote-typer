import AppKit

/// 查询窗口服务器中的窗口。
nonisolated enum WindowList {
    struct Window: Sendable {
        let id: CGWindowID
        let ownerPID: pid_t
        let layer: Int
        /// 全局坐标，左上角为原点。
        let frame: CGRect
    }

    /// 屏幕上的窗口，从前到后排列。
    static func onScreenWindows() -> [Window] {
        guard
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else {
            return []
        }
        return list.compactMap { info in
            guard
                let id = info[kCGWindowNumber as String] as? CGWindowID,
                let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                let frame = frame(from: info)
            else {
                return nil
            }
            return Window(id: id, ownerPID: pid, layer: info[kCGWindowLayer as String] as? Int ?? 0, frame: frame)
        }
    }

    /// 单个窗口的位置（全局坐标，左上角为原点）。窗口已关闭时返回 nil。
    static func frame(of windowID: CGWindowID) -> CGRect? {
        // 数组元素须直接是窗口号数值，而不是 CFNumber 对象
        var values = [UnsafeRawPointer(bitPattern: UInt(windowID))]
        guard
            let array = CFArrayCreate(nil, &values, 1, nil),
            let list = CGWindowListCreateDescriptionFromArray(array) as? [[String: Any]],
            let info = list.first
        else {
            return nil
        }
        return frame(from: info)
    }

    /// 某个 App 最前面的普通窗口，忽略工具条等小窗口。
    static func mainWindow(of pid: pid_t) -> Window? {
        onScreenWindows().first { $0.ownerPID == pid && $0.layer == 0 && $0.frame.width > 200 && $0.frame.height > 150 }
    }

    /// 窗口所在屏幕每个点的像素数（Retina 屏为 2），按窗口中心所在的屏幕算。
    @MainActor
    static func pixelScale(of frame: CGRect) -> Int {
        let cocoa = cocoaRect(frame)
        let center = CGPoint(x: cocoa.midX, y: cocoa.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main
        return max(1, Int((screen?.backingScaleFactor ?? 1).rounded()))
    }

    /// 全局坐标（左上角为原点）转为 Cocoa 屏幕坐标（左下角为原点）。
    static func cocoaRect(_ rect: CGRect) -> CGRect {
        let height = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func frame(from info: [String: Any]) -> CGRect? {
        guard let bounds = info[kCGWindowBounds as String] as? NSDictionary else { return nil }
        return CGRect(dictionaryRepresentation: bounds)
    }
}
