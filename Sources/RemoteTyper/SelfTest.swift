import AppKit
import ImageIO
import RemoteTyperCore
import UniformTypeIdentifiers

/// 调试用：设置环境变量 REMOTETYPER_SELFTEST=目录 时，在当前目标 App 上自动校准一次，再连续识别几次，
/// 把每一步的结果（log.txt）和截图（只有右下角和图标附近）写到该目录，保存校准结果后退出。
///
/// 会在目标里按两次切换键，远程最后回到原来的状态。REMOTETYPER_SELFTEST_TARGET=标识 指定目标 App，
/// REMOTETYPER_SELFTEST_DETECT_ONLY=1 时不校准、不按键，只用保存的结果识别。要用 `open --env` 启动，
/// 从终端直接运行时截图权限算在终端头上。
enum SelfTest {
    static func runIfRequested(_ controller: MainWindowController) {
        guard let path = ProcessInfo.processInfo.environment["REMOTETYPER_SELFTEST"] else { return }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var log: [String] = []
        var count = 0
        func note(_ text: String, _ image: GrayImage? = nil) {
            if let image {
                count += 1
                let name = String(
                    format: "%02d-%@.png", count, String(text.prefix(20)).replacingOccurrences(of: " ", with: "_"))
                write(image, to: directory.appendingPathComponent(name))
                log.append("\(text) -> \(name) (\(image.width)x\(image.height))")
            } else {
                log.append(text)
            }
            try? log.joined(separator: "\n").write(
                to: directory.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
        }
        AutoCalibration.trace = { text, image in note(text, image) }
        Task {
            defer { NSApp.terminate(nil) }
            try? await Task.sleep(for: .seconds(1))
            let environment = ProcessInfo.processInfo.environment
            if let bundleID = environment["REMOTETYPER_SELFTEST_TARGET"] {
                let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                note(
                    "candidates \(apps.map { "\($0.processIdentifier) window \(WindowList.mainWindow(of: $0.processIdentifier)?.frame.debugDescription ?? "-")" })"
                )
                note(controller.selectTarget(bundleID: bundleID))
            }
            guard let target = controller.calibrationTarget() else {
                note("no target window")
                return
            }
            note("target \(target.app) window \(target.windowSize) scale \(target.scale)")
            // 从终端启动时本程序在后台，后台 App 不能把别的 App 切到前台，先切到自己
            var activated = false
            for _ in 0..<3 where !activated {
                NSApp.activate()
                controller.window.makeKeyAndOrderFront(nil)
                try? await Task.sleep(for: .milliseconds(500))
                activated = await controller.typerActivateTarget()
            }
            if !activated,
                let url = NSWorkspace.shared.frontmostApplication.flatMap({ _ in
                    NSRunningApplication.runningApplications(withBundleIdentifier: target.app).first?.bundleURL
                })
            {
                // 后台启动的程序常被拒绝切换前台，改由系统打开目标 App
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = true
                _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
                try? await Task.sleep(for: .milliseconds(800))
                activated = controller.typerIsTargetFrontmost()
            }
            guard activated else {
                note(
                    "couldn't activate target; active \(NSApp.isActive) frontmost "
                        + "\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-")")
                return
            }
            try? await Task.sleep(for: .milliseconds(300))
            if environment["REMOTETYPER_SELFTEST_DETECT_ONLY"] != nil {
                await detectOnly(controller, note: note)
                NSApp.activate()
                return
            }
            do {
                let found = try await AutoCalibration.run(
                    windowID: target.windowID, area: CGRect(origin: .zero, size: target.windowSize),
                    usesWholeArea: false, toggleKey: Preferences.toggleKey,
                    settle: .milliseconds(Preferences.settleMilliseconds),
                    isTargetFrontmost: { controller.typerIsTargetFrontmost() })
                note("found \(found.region)")
                note("ocr current \(String(describing: IndicatorReader.read(found.current)))")
                note("ocr other \(String(describing: IndicatorReader.read(found.other)))")
                // 按文字识别的结果保存，和设置面板里校准完成时一样
                let isEnglish = IndicatorReader.isEnglish(current: found.current, other: found.other) ?? true
                CalibrationStore.save(
                    Calibration(
                        region: found.region, english: isEnglish ? found.current : found.other,
                        chinese: isEnglish ? found.other : found.current),
                    app: target.app, windowSize: target.windowSize, scale: target.scale)
                // 按发送时的做法：回到本程序，读出保存的结果，切到目标，用目标最前面的窗口截图识别
                NSApp.activate()
                try await Task.sleep(for: .milliseconds(500))
                guard let saved = controller.savedCalibration() else {
                    note("saved calibration not found")
                    return
                }
                note("saved region \(saved.region)")
                _ = await controller.typerActivateTarget()
                try await Task.sleep(for: .milliseconds(150))
                for index in 0..<5 {
                    guard let window = controller.calibrationTarget() else {
                        note("no window")
                        return
                    }
                    let image = try await ScreenCapture.captureIndicator(
                        windowID: window.windowID, region: saved.region)
                    let result = saved.reference.classify(image)
                    note(
                        "detect\(index) \(result.mode) toEN \(String(describing: result.englishDifference)) "
                            + "toZH \(String(describing: result.chineseDifference))", image)
                    try await Task.sleep(for: .milliseconds(400))
                }
            } catch {
                note("error \(error)")
            }
            NSApp.activate()
        }
    }

    /// 不按键，只用保存的校准结果识别几次，和发送前的识别相同。
    private static func detectOnly(_ controller: MainWindowController, note: (String, GrayImage?) -> Void) async {
        guard let calibration = controller.savedCalibration() else {
            note("saved calibration not found", nil)
            return
        }
        note("saved region \(calibration.region)", nil)
        note("reference english", calibration.english)
        note("reference chinese", calibration.chinese)
        for index in 0..<3 {
            guard let target = controller.calibrationTarget(),
                let outcome = try? await IndicatorDetector.detect(windowID: target.windowID, calibration: calibration)
            else {
                note("detect\(index) capture failed", nil)
                return
            }
            let result = outcome.result
            note(
                "detect\(index) \(result.mode) toEN \(String(describing: result.englishDifference)) "
                    + "toZH \(String(describing: result.chineseDifference))", outcome.image)
            if let wide = outcome.wideImage { note("detect\(index) wide", wide) }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }

    private static func write(_ image: GrayImage, to url: URL) {
        guard let cgImage = image.cgImage,
            let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else {
            return
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        CGImageDestinationFinalize(destination)
    }
}

/// 调试用：设置环境变量 REMOTETYPER_DEMO_UPDATE=1 时，演示一遍更新进度窗口（检查、下载、校验、重启的文字和进度），
/// 不下载也不安装，演示完关闭窗口。点「取消」提前结束。
enum UpdateDemo {
    static func runIfRequested() {
        guard ProcessInfo.processInfo.environment["REMOTETYPER_DEMO_UPDATE"] != nil else { return }
        let window = UpdateProgressWindow()
        var cancelled = false
        window.onCancel = { cancelled = true }
        Task {
            defer { window.close() }
            window.present()
            try? await Task.sleep(for: .seconds(1.5))
            let version = "0.1.4"
            let total: Int64 = 1_316_042
            window.beginDownload(String(localized: "Downloading RemoteTyper \(version)…"), expected: total)
            for step in 0...100 where !cancelled {
                window.updateDownload(received: total * Int64(step) / 100, expected: total)
                try? await Task.sleep(for: .milliseconds(60))
            }
            guard !cancelled else { return }
            window.setStatus(String(localized: "Verifying Update…"))
            try? await Task.sleep(for: .seconds(1.5))
            guard !cancelled else { return }
            window.setStatus(String(localized: "Restarting…"), cancellable: false)
            try? await Task.sleep(for: .seconds(1.5))
        }
    }
}
