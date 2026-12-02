import CoreGraphics
import Foundation
import RemoteTyperCore

/// 发送过程中需要主线程做的事：切换前台、查询前台、更新界面。
protocol TyperDelegate: AnyObject, Sendable {
    func typerActivateTarget() async -> Bool
    func typerIsTargetFrontmost() -> Bool
    /// 目标不在前台时调用：使用者在拖本程序的窗口就等松手、切回目标并返回 true，否则返回 false。
    func typerResumeAfterWindowDrag() async -> Bool
    /// 切换完成后才返回。
    func typerSwitchMacInputSource() async
    func typerRestoreMacInputSource()
    func typer(didType count: Int, of total: Int)
    func typer(didDetect result: InputModeReference.Result)
    /// 按「中」发送时已按过切换键，界面改回「英」。
    func typerDidSwitchRemoteToEnglish()
}

/// 一次发送：在后台按计划逐字符合成按键。取消所在的 Task 即停止。
nonisolated struct Typer: Sendable {
    /// 发送前确认远程输入法的方式。
    struct RemoteSetup: Sendable {
        var mode: RemoteInputMode
        var toggleKey: ToggleKey
        var settle: Duration
        var reference: InputModeReference?
        var windowID: CGWindowID?
        var region: CGRect?
    }

    enum Outcome: Sendable {
        case finished(total: Int)
        case stopped(typed: Int, total: Int)
        case focusLost(typed: Int, total: Int)
        case failed(String)
    }

    let plan: TypingPlan
    let charactersPerSecond: Int
    let switchesMacInputSource: Bool
    let remote: RemoteSetup
    let delegate: any TyperDelegate

    func run() async -> Outcome {
        // 等使用者松开 ⌘↩ 等修饰键，最多 2 秒
        for _ in 0..<40 where KeySender.isModifierHeld {
            try? await Task.sleep(for: .milliseconds(50))
        }
        // 先切 Mac 输入法再激活目标：App 被激活时按当前输入法建立输入上下文，
        // 反过来的话，目标刚到前台的一小段时间里可能还在用拼音输入法
        if switchesMacInputSource { await delegate.typerSwitchMacInputSource() }
        guard await delegate.typerActivateTarget() else {
            if switchesMacInputSource { await delegate.typerRestoreMacInputSource() }
            return .failed(String(localized: "Couldn't bring the target app to the front. Nothing was typed."))
        }
        let outcome = await typeAll()
        if switchesMacInputSource { await delegate.typerRestoreMacInputSource() }
        return outcome
    }

    private func typeAll() async -> Outcome {
        try? await Task.sleep(for: .milliseconds(150))
        if plan.needsEnglishInput, let problem = await ensureRemoteEnglish() {
            return .failed(problem)
        }
        let total = plan.steps.count
        let interval = Duration.milliseconds(1000 / max(1, charactersPerSecond))
        for (index, step) in plan.steps.enumerated() {
            if Task.isCancelled || KeySender.isEscapePressed { return .stopped(typed: index, total: total) }
            if await !delegate.typerIsTargetFrontmost() {
                let resumed = await delegate.typerResumeAfterWindowDrag()
                if Task.isCancelled || KeySender.isEscapePressed { return .stopped(typed: index, total: total) }
                guard resumed else { return .focusLost(typed: index, total: total) }
                // 和开始发送时一样，等目标建立好输入上下文
                try? await Task.sleep(for: .milliseconds(150))
            }
            KeySender.send(step.keystroke)
            if (index + 1) % 5 == 0 { await delegate.typer(didType: index + 1, of: total) }
            // 回车后给远程留出执行和回显的时间
            let pause = step.character == "\n" ? max(interval, .milliseconds(300)) : interval
            do {
                try await Task.sleep(for: pause)
            } catch {
                return .stopped(typed: index + 1, total: total)
            }
        }
        return .finished(total: total)
    }

    /// 确保远程输入法是英文。返回 nil 表示可以开始，否则是停止的原因。
    private func ensureRemoteEnglish() async -> String? {
        switch remote.mode {
        case .english:
            return nil
        case .chinese:
            // 使用者说是中文：按一次切换键，不再截图核对
            KeySender.toggle(remote.toggleKey)
            try? await Task.sleep(for: remote.settle)
            await delegate.typerDidSwitchRemoteToEnglish()
            return nil
        case .auto:
            guard remote.reference != nil, remote.windowID != nil, remote.region != nil else {
                return String(
                    localized: "Auto-detect isn't calibrated yet. Calibrate in Settings, or choose EN or 中 by hand.")
            }
            switch await detect() {
            case .english:
                return nil
            case .unknown:
                return String(
                    localized:
                        "Can't tell whether the remote input method is 中 or EN. Check the lower-right corner and choose by hand."
                )
            case .chinese:
                // 只按一次：再按会切回中文
                KeySender.toggle(remote.toggleKey)
                let clock = ContinuousClock()
                let deadline = clock.now + remote.settle * 3
                try? await Task.sleep(for: remote.settle)
                while clock.now < deadline {
                    if await detect() == .english { return nil }
                    try? await Task.sleep(for: .milliseconds(200))
                }
                return String(
                    localized:
                        "Pressed the switch key, but the remote still isn't EN. Check the lower-right corner and choose by hand."
                )
            }
        }
    }

    private func detect() async -> DetectedInputMode {
        guard let reference = remote.reference, let windowID = remote.windowID, let region = remote.region,
            let image = try? await ScreenCapture.capture(windowID: windowID, region: region)
        else {
            return .unknown
        }
        let result = reference.classify(image)
        await delegate.typer(didDetect: result)
        return result.mode
    }
}
