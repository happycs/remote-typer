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

    /// 截取窗口中的区域，转成灰度图。
    /// - Parameters:
    ///   - windowID: 目标窗口。
    ///   - region: 相对窗口左上角的区域，单位为点。
    /// - Returns: 区域的灰度图，像素尺寸按屏幕缩放比例计算。
    /// - Throws: 窗口已关闭时抛出 `Failure.windowNotFound`；没有屏幕录制权限或截图失败时抛出系统错误。
    static func capture(windowID: CGWindowID, region: CGRect) async throws -> GrayImage {
        let window = try await window(windowID)
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        configuration.sourceRect = region
        configuration.width = max(1, Int(region.width * scale))
        configuration.height = max(1, Int(region.height * scale))
        configuration.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return gray(image)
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

extension GrayImage {
    /// 设置面板中显示的参考图缩略图。
    var image: NSImage? {
        let data = Data(pixels) as CFData
        guard
            let provider = CGDataProvider(data: data),
            let cgImage = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else {
            return nil
        }
        return NSImage(cgImage: cgImage, size: .zero)
    }
}
