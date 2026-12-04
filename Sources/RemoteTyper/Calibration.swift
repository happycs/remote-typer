import Foundation
import RemoteTyperCore

/// 远程「中/英」图标的位置和两张参考图。
nonisolated struct Calibration: Codable, Sendable {
    /// 相对目标窗口左上角的区域，单位为点。窗口挪动后仍然有效，大小变了就不再适用。
    let region: CGRect
    /// 按屏幕原始像素截的图标：宽高为区域的点数乘以每点像素数。
    let english: GrayImage
    let chinese: GrayImage

    var reference: InputModeReference { InputModeReference(english: english, chinese: chinese) }
}

/// 按目标 App、窗口大小和屏幕的每点像素数分别保存校准结果，退出后仍然有效。
/// 同一个 App 窗口化和全屏各校准一次即可；窗口挪到另一种屏幕（Retina 与否）上要再校准。
///
/// 只保存图标附近的小图（自动找到的图标通常不到 30×30 点），不保存整窗截图。
enum CalibrationStore {
    /// 0.1.3 之前按点截图的结果存在 calibrations 下，与现在的截图对不上，不再读取。
    private static let key = "calibrations.pixels"
    /// 最多保存的条数，超出时丢掉最早的。
    private static let limit = 20

    private struct Entry: Codable {
        let calibration: Calibration
        let saved: Date
    }

    static func load(app: String, windowSize: CGSize, scale: Int) -> Calibration? {
        entries()[id(app: app, windowSize: windowSize, scale: scale)]?.calibration
    }

    static func save(_ calibration: Calibration, app: String, windowSize: CGSize, scale: Int) {
        var entries = entries()
        entries[id(app: app, windowSize: windowSize, scale: scale)] = Entry(calibration: calibration, saved: Date())
        while entries.count > limit, let oldest = entries.min(by: { $0.value.saved < $1.value.saved })?.key {
            entries[oldest] = nil
        }
        if let data = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(data, forKey: key) }
        UserDefaults.standard.removeObject(forKey: "calibrations")
    }

    private static func entries() -> [String: Entry] {
        guard let data = UserDefaults.standard.data(forKey: key),
            let entries = try? JSONDecoder().decode([String: Entry].self, from: data)
        else {
            return [:]
        }
        return entries
    }

    private static func id(app: String, windowSize: CGSize, scale: Int) -> String {
        "\(app) \(Int(windowSize.width.rounded()))x\(Int(windowSize.height.rounded()))@\(scale)x"
    }
}
