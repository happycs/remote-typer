import AppKit
import RemoteTyperCore
import SwiftUI

/// 设置面板：输入方式、远程中英文切换与校准、窗口透明度。从主窗口右上角弹出。
/// 用系统的分组表单（与「系统设置」相同的样式），校准等操作仍由本控制器处理。
final class SettingsViewController: NSViewController {
    private unowned let host: MainWindowController
    private let regionPicker = RegionPicker()
    private let model = SettingsModel()

    init(host: MainWindowController) {
        self.host = host
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        model.onTypingOptionsChange = { [weak host] in host?.typingOptionsDidChange() }
        model.onOpacityChange = { [weak host] in host?.setOpacity($0) }
        let actions = SettingsActions(
            pickRegion: { [weak self] in self?.pickRegion() },
            detectOnce: { [weak self] in self?.detectOnce() },
            record: { [weak self] in self?.record(english: $0) })
        let hosting = NSHostingView(rootView: SettingsView(model: model, actions: actions))
        hosting.sizingOptions = [.intrinsicContentSize]
        view = hosting
        preferredContentSize = hosting.fittingSize
    }

    /// 「代码页」一行按需显示，高度会变；弹出框跟着内容调整大小。
    override func viewDidLayout() {
        super.viewDidLayout()
        let size = view.fittingSize
        if size != preferredContentSize { preferredContentSize = size }
    }

    // MARK: - 校准

    private func say(_ text: String) {
        model.calibrationStatus = text
    }

    private func pickRegion() {
        guard let windowID = host.captureWindow(report: say) else { return }
        Task {
            do {
                let frame = try await ScreenCapture.frame(of: windowID)
                regionPicker.pick(over: frame) { [self] region in
                    guard let region else { return }
                    host.calibration.setRegion(region)
                    calibrationDidReset(keepingRegion: true)
                    say(String(localized: "Selected. Switch the remote to EN, then click Record EN."))
                }
            } catch {
                say(error.localizedDescription)
            }
        }
    }

    private func record(english: Bool) {
        guard let region = host.calibration.region else {
            say(String(localized: "Click Select Indicator first."))
            return
        }
        guard let windowID = host.captureWindow(report: say) else { return }
        Task {
            do {
                let image = try await ScreenCapture.capture(windowID: windowID, region: region)
                host.calibration.record(image, english: english)
                if english {
                    model.englishThumbnail = image.image
                } else {
                    model.chineseThumbnail = image.image
                }
                if host.calibration.isComplete {
                    host.calibrationDidComplete()
                    say(
                        String(
                            localized:
                                "Calibrated, and Remote input is now Auto. Check that the two thumbnails show EN and 中."
                        ))
                } else if english {
                    say(String(localized: "Recorded EN. Switch the remote to 中, then click Record 中."))
                } else {
                    say(String(localized: "Recorded 中. Switch the remote to EN, then click Record EN."))
                }
            } catch {
                say(String(localized: "Screenshot failed: \(error.localizedDescription)"))
            }
        }
    }

    private func detectOnce() {
        guard let reference = host.calibration.reference, let region = host.calibration.region else {
            say(String(localized: "Not calibrated yet. Select the indicator, then record EN and 中."))
            return
        }
        guard let windowID = host.captureWindow(report: say) else { return }
        Task {
            do {
                let image = try await ScreenCapture.capture(windowID: windowID, region: region)
                show(reference.classify(image))
            } catch {
                say(String(localized: "Screenshot failed: \(error.localizedDescription)"))
            }
        }
    }

    /// 显示识别结果和两个差值，方便判断阈值是否合适。
    func show(_ result: InputModeReference.Result) {
        let mode =
            switch result.mode {
            case .english: "EN"
            case .chinese: "中"
            case .unknown: String(localized: "Unknown")
            }
        let english = result.englishDifference.map { String(format: "%.1f", $0) } ?? "–"
        let chinese = result.chineseDifference.map { String(format: "%.1f", $0) } ?? "–"
        say(String(localized: "Detected: \(mode) (difference from EN \(english), from 中 \(chinese))"))
    }

    /// 目标 App 变了或重新框选，清掉参考图缩略图。
    func calibrationDidReset(keepingRegion: Bool = false) {
        model.englishThumbnail = nil
        model.chineseThumbnail = nil
        if !keepingRegion {
            say(SettingsModel.calibrationHint)
        }
    }
}

/// 设置面板的状态。改动立即写入 `Preferences`。
@Observable
final class SettingsModel {
    static let calibrationHint = String(
        localized: "After calibrating, choose Auto and RemoteTyper detects and switches 中/EN for you.")

    @ObservationIgnored var onTypingOptionsChange: () -> Void = {}
    @ObservationIgnored var onOpacityChange: (Double) -> Void = { _ in }

    var asciiMethod = Preferences.asciiMethod {
        didSet { Preferences.asciiMethod = asciiMethod; onTypingOptionsChange() }
    }
    var codePage = Preferences.codePage {
        didSet { Preferences.codePage = codePage; onTypingOptionsChange() }
    }
    var charactersPerSecond = Preferences.charactersPerSecond {
        didSet { Preferences.charactersPerSecond = charactersPerSecond }
    }
    var sendsReturn = Preferences.sendsReturn {
        didSet { Preferences.sendsReturn = sendsReturn; onTypingOptionsChange() }
    }
    var switchesMacInputSource = Preferences.switchesMacInputSource {
        didSet { Preferences.switchesMacInputSource = switchesMacInputSource }
    }
    var toggleKey = Preferences.toggleKey {
        didSet { Preferences.toggleKey = toggleKey }
    }
    var settleMilliseconds = Preferences.settleMilliseconds {
        didSet { Preferences.settleMilliseconds = settleMilliseconds }
    }
    var windowOpacity = Preferences.windowOpacity {
        didSet { Preferences.windowOpacity = windowOpacity; onOpacityChange(windowOpacity) }
    }

    var englishThumbnail: NSImage?
    var chineseThumbnail: NSImage?
    var calibrationStatus = SettingsModel.calibrationHint
}

struct SettingsActions {
    let pickRegion: () -> Void
    let detectOnce: () -> Void
    let record: (_ english: Bool) -> Void
}

/// 界面文字都用 String 的 localized 初始化方法取得：界面文字检查脚本只认这种写法，不认 SwiftUI 的 LocalizedStringKey。
struct SettingsView: View {
    @Bindable var model: SettingsModel
    let actions: SettingsActions

    var body: some View {
        Form {
            Section {
                Picker(String(localized: "Letters and symbols"), selection: $model.asciiMethod) {
                    Text(String(localized: "A  Key codes")).tag(AsciiMethod.keyCode)
                    Text(String(localized: "C  Option + keypad")).tag(AsciiMethod.altCode)
                }
                // 中文的发送方式在主窗口切换。代码页只对 Alt 编码有用
                if model.asciiMethod == .altCode {
                    Picker(String(localized: "Code page"), selection: $model.codePage) {
                        Text(String(localized: "936 Simplified")).tag(CodePage.simplifiedChinese)
                        Text(String(localized: "950 Traditional")).tag(CodePage.traditionalChinese)
                    }
                }
                Picker(String(localized: "Speed"), selection: $model.charactersPerSecond) {
                    ForEach(Preferences.speedChoices, id: \.self) { value in
                        Text(String(localized: "\(value) chars/s")).tag(value)
                    }
                }
            }
            Section {
                Toggle(String(localized: "Press Return at line breaks (runs each line)"), isOn: $model.sendsReturn)
                Toggle(
                    String(localized: "Switch the Mac to an English keyboard while typing"),
                    isOn: $model.switchesMacInputSource)
                LabeledContent(String(localized: "Opacity")) {
                    Slider(value: $model.windowOpacity, in: 0.3...1)
                        .frame(width: 140)
                }
            }
            Section {
                Picker(String(localized: "Switch key"), selection: $model.toggleKey) {
                    Text("Shift").tag(ToggleKey.shift)
                    Text("Ctrl+Space").tag(ToggleKey.controlSpace)
                }
                Picker(String(localized: "Wait after switching"), selection: $model.settleMilliseconds) {
                    ForEach(Preferences.settleChoices, id: \.self) { value in
                        Text(String(localized: "\(value) ms")).tag(value)
                    }
                }
                LabeledContent(String(localized: "Indicator")) {
                    Button(String(localized: "Select Indicator"), action: actions.pickRegion)
                    Button(String(localized: "Detect Once"), action: actions.detectOnce)
                }
                LabeledContent(String(localized: "References")) {
                    Button(String(localized: "Record EN")) { actions.record(true) }
                    Thumbnail(image: model.englishThumbnail)
                    Button(String(localized: "Record 中")) { actions.record(false) }
                    Thumbnail(image: model.chineseThumbnail)
                }
            } header: {
                Text(String(localized: "Remote 中/EN"))
            } footer: {
                Text(model.calibrationStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .controlSize(.small)
        .scrollDisabled(true)
        // 弹出框在 macOS 26 是半透明玻璃，透出背后的内容；表单用不透明的标准背景
        .scrollContentBackground(.hidden)
        .background(Color(nsColor: .windowBackgroundColor))
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// 参考图缩略图，没有图时显示空框。
private struct Thumbnail: View {
    let image: NSImage?

    var body: some View {
        RoundedRectangle(cornerRadius: 4)
            .strokeBorder(.separator)
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().scaledToFit().padding(1)
                }
            }
            .frame(width: 44, height: 26)
    }
}
