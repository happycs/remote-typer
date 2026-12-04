import AppKit
import RemoteTyperCore

/// 检查更新：只在使用者点菜单时检查，发现新版本后由使用者决定是否下载安装。
/// 下载、校验、替换 App 后重启。没有后台定时检查，也不静默安装。
final class Updater {
    /// 发送中不能更新，由主窗口提供。
    var canUpdate: () -> Bool = { true }
    private(set) var isBusy = false
    private var task: Task<Void, Never>?
    private var progress: UpdateProgressWindow?
    private var terminationCompletion: (() -> Void)?

    private static let releasesAPI = "https://api.github.com/repos/iwaller/remote-typer/releases/latest"
    private static let releasesPage = "https://github.com/iwaller/remote-typer/releases"

    func checkForUpdates() {
        if isBusy {
            progress?.present()
            return
        }
        guard canUpdate() else {
            showFailure(.busy)
            return
        }
        let window = UpdateProgressWindow()
        window.onCancel = { [weak self] in self?.cancel() }
        progress = window
        isBusy = true
        window.present()
        task = Task { await run(window) }
    }

    /// 退出时先取消更新并清理暂存文件，完成后再回复 AppKit。
    func cancelForTermination(_ completion: @escaping () -> Void) -> Bool {
        guard isBusy else { return false }
        terminationCompletion = completion
        cancel()
        return true
    }

    private func cancel() {
        task?.cancel()
        if let progress, let sheet = progress.attachedSheet { progress.endSheet(sheet, returnCode: .abort) }
        progress?.setStatus(String(localized: "Cancelling…"), cancellable: false)
    }

    private func run(_ window: UpdateProgressWindow) async {
        var staging: URL?
        var keepStaging = false
        var restart = false
        let session = URLSession(configuration: Self.configuration)
        defer {
            session.invalidateAndCancel()
            if !keepStaging, let staging { try? FileManager.default.removeItem(at: staging) }
            progress?.close()
            progress = nil
            task = nil
            isBusy = false
            if let completion = terminationCompletion {
                terminationCompletion = nil
                completion()
            } else if restart {
                NSApp.terminate(nil)
            }
        }
        do {
            guard let api = URL(string: Self.releasesAPI), let page = URL(string: Self.releasesPage),
                let current = AppVersion(Self.currentVersion)
            else {
                throw UpdateError.invalidRelease
            }
            let source = try UpdateSource(api: api, page: page)
            let release = try await fetchRelease(source, session: session)
            guard let version = release.version else { throw UpdateError.invalidRelease }
            if version <= current {
                _ = await ask(
                    on: window, title: String(localized: "RemoteTyper Is Up to Date"),
                    message: String(localized: "You have version \(Self.currentVersion)."),
                    buttons: [String(localized: "OK")])
                return
            }
            let message = String(
                localized: "You have version \(Self.currentVersion). RemoteTyper will restart after installation.")
            let choice = await ask(
                on: window, title: String(localized: "RemoteTyper \(version.description) Is Available"),
                message: release.summary.isEmpty ? message : message + "\n\n" + release.summary,
                buttons: [
                    String(localized: "Download and Install"), String(localized: "Later"),
                    String(localized: "Open Release Page"),
                ])
            try Task.checkCancellation()
            if choice == .alertThirdButtonReturn {
                if let url = URL(string: release.htmlUrl) { NSWorkspace.shared.open(url) }
                return
            }
            guard choice == .alertFirstButtonReturn else { return }
            guard canUpdate() else { throw UpdateError.busy }

            let app = Bundle.main.bundleURL
            try UpdatePackage.checkLocation(app)
            let directory = try FileManager.default.url(
                for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
            staging = directory
            let expected = release.packageSize
            window.beginDownload(
                String(localized: "Downloading RemoteTyper \(version.description)…"), expected: expected)
            let zip = directory.appendingPathComponent(UpdateRelease.packageName)
            try await download(
                release.packageURL(source: source), to: zip, limit: UpdateArchive.maxPackageSize, source: source,
                session: session
            ) { received, total in
                window.updateDownload(received: received, expected: expected ?? total)
            }
            window.setStatus(String(localized: "Verifying Update…"))
            let signatureFile = directory.appendingPathComponent(UpdateRelease.signatureName)
            do {
                try await download(
                    release.signatureURL(source: source), to: signatureFile, limit: UpdateArchive.maxSignatureSize,
                    source: source, session: session)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw UpdateError.invalidSignature
            }
            let signature = try Data(contentsOf: signatureFile)
            let candidate = try await Task.detached {
                try UpdatePackage.prepare(
                    zip, signature: signature, into: directory, expected: version, current: current)
            }.value
            try Task.checkCancellation()
            // 交换前先准备好重启脚本；交换成功并通知它之后才会启动新版本
            let relaunch = try Relaunch(app: app, staging: directory)
            do {
                try UpdatePackage.exchange(app, with: candidate, permitted: canUpdate, afterSwap: relaunch.arm)
            } catch UpdateError.rollback {
                // 换不回旧版：旧版留在暂存目录里，不能删
                keepStaging = true
                relaunch.cancel()
                throw UpdateError.rollback
            } catch {
                relaunch.cancel()
                throw error
            }
            keepStaging = true
            restart = true
            window.setStatus(String(localized: "Restarting…"), cancellable: false)
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            let choice = await ask(
                on: window, title: String(localized: "Couldn't Update RemoteTyper"),
                message: Self.message(for: error),
                buttons: [String(localized: "OK"), String(localized: "Open Release Page")])
            if choice == .alertSecondButtonReturn, let page = URL(string: Self.releasesPage) {
                NSWorkspace.shared.open(page)
            }
        }
    }

    private func fetchRelease(_ source: UpdateSource, session: URLSession) async throws -> UpdateRelease {
        var request = URLRequest(url: source.api)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let delegate = RedirectPolicy(accepts: source.accepts)
        let (data, response) = try await session.data(for: request, delegate: delegate)
        try Task.checkCancellation()
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 404 { throw UpdateError.noRelease }
        guard status == 200, data.count <= 2 * 1024 * 1024, response.url.map(source.accepts) == true else {
            throw UpdateError.network
        }
        return try UpdateRelease.parse(data, source: source)
    }

    /// 下载附件到 `destination`，超过 `limit` 字节即中止。进度在主线程回调。
    private func download(
        _ url: URL, to destination: URL, limit: Int, source: UpdateSource, session: URLSession,
        progress: (@MainActor (Int64, Int64) -> Void)? = nil
    ) async throws {
        let delegate = RedirectPolicy(accepts: source.acceptsDownload)
        let (bytes, response) = try await session.bytes(from: url, delegate: delegate)
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.url.map(source.acceptsDownload) == true,
            response.expectedContentLength <= Int64(limit)
        else {
            throw UpdateError.network
        }
        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw UpdateError.location
        }
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }
        var buffer = Data()
        var received: Int64 = 0
        var lastReport = ContinuousClock.now
        for try await byte in bytes {
            buffer.append(byte)
            guard buffer.count >= 64 * 1024 else { continue }
            received += Int64(buffer.count)
            guard received <= Int64(limit) else { throw UpdateError.network }
            try handle.write(contentsOf: buffer)
            buffer.removeAll(keepingCapacity: true)
            if ContinuousClock.now - lastReport > .milliseconds(100) {
                lastReport = .now
                progress?(received, response.expectedContentLength)
            }
        }
        received += Int64(buffer.count)
        guard received <= Int64(limit) else { throw UpdateError.network }
        try handle.write(contentsOf: buffer)
        try Task.checkCancellation()
        progress?(received, received)
    }

    private func showFailure(_ error: UpdateError) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Couldn't Update RemoteTyper")
        alert.informativeText = Self.message(for: error)
        alert.runModal()
    }

    private func ask(
        on window: NSWindow, title: String, message: String, buttons: [String]
    ) async -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        buttons.forEach { alert.addButton(withTitle: $0) }
        return await alert.beginSheetModal(for: window)
    }

    private static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    private static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpAdditionalHeaders = ["User-Agent": "RemoteTyper/\(currentVersion)"]
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 180
        return configuration
    }

    private static func message(for error: Error) -> String {
        switch error as? UpdateError {
        case .invalidRelease:
            String(localized: "The release information is invalid. Try again later.")
        case .noRelease:
            String(localized: "No release is available yet. Check the release page or try again later.")
        case .network, nil:
            String(localized: "Couldn't download the update. Check your network connection and try again.")
        case .invalidPackage:
            String(
                localized:
                    "The update package is incomplete or doesn't match the release. The current app wasn't replaced.")
        case .invalidSignature:
            String(localized: "The update signature is missing or invalid. The current app wasn't replaced.")
        case .untrusted:
            String(localized: "The update package failed its integrity checks. The current app wasn't replaced.")
        case .incompatible:
            String(localized: "The update doesn't support this Mac or macOS version.")
        case .location:
            String(
                localized:
                    "RemoteTyper can't be replaced where it is. Move it to the Applications folder and try again, or install the update by hand."
            )
        case .busy:
            String(localized: "Stop typing before updating.")
        case .restart:
            String(localized: "Couldn't prepare to restart. The current app was kept. Try again later.")
        case .rollback:
            String(
                localized:
                    "The update was installed, but RemoteTyper couldn't restart. Quit and open it again. The previous version is kept in a temporary folder."
            )
        }
    }
}

/// 只允许跳转到 `accepts` 认可的地址。
private final class RedirectPolicy: NSObject, URLSessionTaskDelegate, Sendable {
    private let accepts: @Sendable (URL) -> Bool

    init(accepts: @escaping @Sendable (URL) -> Bool) {
        self.accepts = accepts
    }

    nonisolated func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        request.url.map(accepts) == true ? request : nil
    }
}

/// 替换完成后重启的脚本：收到 restart 才等本进程退出（最多 30 秒）、打开新版本、删掉暂存目录；
/// 管道关闭（交换失败或取消）时什么也不做。路径以参数传入，不拼进脚本。
private final class Relaunch {
    private let process = Process()
    private let pipe = Pipe()

    init(app: URL, staging: URL) throws {
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c",
            """
            IFS= read -r action || exit 0
            [ "$action" = restart ] || exit 0
            i=0
            while kill -0 "$1" 2>/dev/null; do
                i=$((i + 1))
                [ "$i" -ge 150 ] && exit 0
                sleep 0.2
            done
            /usr/bin/open "$2"
            /bin/rm -rf "$3"
            """,
            "remote-typer-update", String(getpid()), app.path, staging.path,
        ]
        process.standardInput = pipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        try pipe.fileHandleForReading.close()
    }

    func cancel() {
        try? pipe.fileHandleForWriting.close()
    }

    func arm() throws {
        try pipe.fileHandleForWriting.write(contentsOf: Data("restart\n".utf8))
        try pipe.fileHandleForWriting.close()
    }
}

/// 检查、下载、校验时显示的进度窗口。
final class UpdateProgressWindow: NSWindow {
    var onCancel: (() -> Void)?
    private let status = NSTextField(labelWithString: String(localized: "Checking for Updates…"))
    private let indicator = NSProgressIndicator()
    private let cancelButton = NSButton(title: String(localized: "Cancel"), target: nil, action: nil)
    private var downloadTitle: String?

    init() {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 370, height: 120), styleMask: [.titled], backing: .buffered,
            defer: true)
        title = String(localized: "RemoteTyper Update")
        isReleasedWhenClosed = false
        // 主窗口浮在上层，进度窗口和它的提示也要浮在上层，否则被挡住
        level = .floating
        cancelButton.target = self
        cancelButton.action = #selector(cancelClicked)
        cancelButton.keyEquivalent = "\u{1b}"
        indicator.style = .bar
        indicator.isIndeterminate = true
        indicator.startAnimation(nil)
        // 文字长时截断，不撑宽窗口
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [status, indicator, cancelButton])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        // 窗口宽度固定，进度条和文字随两侧留白撑满，左右边距一致
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            content.widthAnchor.constraint(equalToConstant: 370),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            indicator.widthAnchor.constraint(equalTo: stack.widthAnchor),
            status.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
        ])
        contentView = content
        setContentSize(content.fittingSize)
        collectionBehavior.insert(.moveToActiveSpace)
        center()
    }

    func present() {
        NSApp.activate()
        makeKeyAndOrderFront(nil)
        attachedSheet?.makeKeyAndOrderFront(nil)
    }

    func beginDownload(_ title: String, expected: Int64?) {
        setStatus(title)
        downloadTitle = title
        if let expected { updateDownload(received: 0, expected: expected) }
    }

    func updateDownload(received: Int64, expected: Int64) {
        guard let title = downloadTitle else { return }
        let detail: String
        if expected > 0 {
            let fraction = min(Double(received) / Double(expected), 1)
            if indicator.isIndeterminate {
                indicator.stopAnimation(nil)
                indicator.isIndeterminate = false
            }
            indicator.doubleValue = fraction * indicator.maxValue
            detail = fraction.formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down))
        } else {
            detail = ByteCountFormatter.string(fromByteCount: received, countStyle: .file)
        }
        status.stringValue = "\(title)  \(detail)"
    }

    func setStatus(_ text: String, cancellable: Bool = true) {
        downloadTitle = nil
        status.stringValue = text
        cancelButton.isEnabled = cancellable
        if !indicator.isIndeterminate {
            indicator.isIndeterminate = true
            indicator.startAnimation(nil)
        }
    }

    @objc private func cancelClicked() { onCancel?() }
}
