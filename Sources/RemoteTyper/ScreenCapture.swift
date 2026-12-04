import AppKit
import RemoteTyperCore
import ScreenCaptureKit

/// 截取目标窗口中的一块区域。只截目标窗口本身，被本程序的窗口挡住也不影响。
nonisolated enum ScreenCapture {
    enum Failure: LocalizedError {
        case windowNotFound

        var errorDescription: String? {
            String(localized: "Can't find the target window. Make sure it isn't minimized.")
        }
    }

    /// 窗口位置（全局坐标，左上角为原点），与截图区域使用同一套坐标。
    static func frame(of windowID: CGWindowID) async throws -> CGRect {
        try await window(windowID).frame
    }

    /// 窗口所在屏幕每个点的像素数（Retina 屏为 2）。
    static func pixelScale(of windowID: CGWindowID) async throws -> Int {
        try await pixelScale(SCContentFilter(desktopIndependentWindow: window(windowID)))
    }

    private static func pixelScale(_ filter: SCContentFilter) -> Int {
        max(1, Int(filter.pointPixelScale.rounded()))
    }

    /// 截取窗口中的区域，转成灰度图。
    ///
    /// 按屏幕的原始像素截，不缩放：参考图从整窗截图中裁出，识别时单独截这一块。缩放过的两种截法
    /// 取样不同，同一个图标会差出一截，原始像素则完全一致。
    /// - Parameters:
    ///   - windowID: 目标窗口。
    ///   - region: 相对窗口左上角的区域，单位为点，应为整数。
    /// - Returns: 区域的灰度图，宽高为区域的点数乘以 `pixelScale(of:)`。
    /// - Throws: 窗口已关闭时抛出 `Failure.windowNotFound`；没有屏幕录制权限或截图失败时抛出系统错误。
    static func capture(windowID: CGWindowID, region: CGRect) async throws -> GrayImage {
        try await capture(window(windowID), region: region)
    }

    private static func capture(_ window: SCWindow, region: CGRect) async throws -> GrayImage {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = CGFloat(pixelScale(filter))
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = region
        configuration.width = max(1, Int((region.width * scale).rounded()))
        configuration.height = max(1, Int((region.height * scale).rounded()))
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return gray(image)
    }

    /// 截图标所在区域及四周一圈（`InputModeReference.searchMargin`），用来识别中/英。不超出窗口。
    static func captureIndicator(windowID: CGWindowID, region: CGRect) async throws -> GrayImage {
        let window = try await window(windowID)
        let margin = CGFloat(InputModeReference.searchMargin)
        let bounds = CGRect(origin: .zero, size: window.frame.size).integral
        let area = region.insetBy(dx: -margin, dy: -margin).integral.intersection(bounds)
        guard !area.isEmpty else { throw Failure.windowNotFound }
        return try await capture(window, region: area)
    }

    private static func window(_ id: CGWindowID) async throws -> SCWindow {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let window = content.windows.first(where: { $0.windowID == id }) else { throw Failure.windowNotFound }
        return window
    }

    private static func gray(_ image: CGImage) -> GrayImage {
        let width = image.width
        let height = image.height
        var pixels = [UInt8](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return GrayImage(width: width, height: height, pixels: pixels)
    }
}

nonisolated extension GrayImage {
    var cgImage: CGImage? {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

extension GrayImage {
    /// 设置面板中显示的参考图缩略图。
    var image: NSImage? {
        cgImage.map { NSImage(cgImage: $0, size: .zero) }
    }
}
