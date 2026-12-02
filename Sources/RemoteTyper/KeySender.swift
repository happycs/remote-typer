import CoreGraphics
import Foundation
import RemoteTyperCore

/// 合成键盘事件。在发送线程上调用，会阻塞几毫秒到几十毫秒。
nonisolated enum KeySender {
    // CGEventSource 只在发送线程上使用
    nonisolated(unsafe) private static let source = CGEventSource(stateID: .hidSystemState)
    private static let modifierKeys: Set<UInt16> = [KeyMap.shift, KeyMap.control, KeyMap.option]
    /// 按下与松开之间的间隔，太短时远程软件可能漏掉按键。
    private static let holdMicroseconds: useconds_t = 8_000

    static func send(_ keystroke: Keystroke) {
        switch keystroke {
        case .key(let key): press(key)
        case .altCode(let value): typeAltCode(value)
        }
    }

    /// 按一次远程的中英文切换键。
    static func toggle(_ key: ToggleKey) {
        switch key {
        case .shift:
            post(KeyMap.shift, down: true, flags: .maskShift)
            usleep(30_000)
            post(KeyMap.shift, down: false)
        case .controlSpace:
            post(KeyMap.control, down: true, flags: .maskControl)
            usleep(20_000)
            tap(KeyMap.space, flags: .maskControl, hold: 30_000)
            usleep(20_000)
            post(KeyMap.control, down: false)
        }
    }

    /// 使用者是否按着 Esc。
    static var isEscapePressed: Bool {
        CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(KeyMap.escape))
    }

    /// 使用者是否还按着修饰键（如刚按完 ⌘↩）。按着时开始发送，会和合成的按键叠加。
    static var isModifierHeld: Bool {
        !CGEventSource.flagsState(.combinedSessionState)
            .intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate]).isEmpty
    }

    private static func press(_ key: KeyMap.Key) {
        if key.shift {
            post(KeyMap.shift, down: true, flags: .maskShift)
            usleep(10_000)
        }
        tap(key.code, flags: key.shift ? .maskShift : [])
        if key.shift {
            usleep(10_000)
            post(KeyMap.shift, down: false)
        }
    }

    /// 按住 Option（到 Windows 上是 Alt），在小键盘输入十进制编码，松开 Option 后 Windows 生成字符。
    private static func typeAltCode(_ value: Int) {
        post(KeyMap.option, down: true, flags: .maskAlternate)
        usleep(10_000)
        for digit in String(value) {
            guard let index = digit.wholeNumberValue else { continue }
            tap(KeyMap.keypadDigits[index], flags: [.maskAlternate, .maskNumericPad])
            usleep(10_000)
        }
        post(KeyMap.option, down: false)
    }

    private static func tap(_ code: UInt16, flags: CGEventFlags, hold: useconds_t = holdMicroseconds) {
        post(code, down: true, flags: flags)
        usleep(hold)
        post(code, down: false, flags: flags)
    }

    private static func post(_ code: UInt16, down: Bool, flags: CGEventFlags = []) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(code), keyDown: down) else {
            return
        }
        // 单独按修饰键时，接收方看的是修饰键状态变化事件
        if modifierKeys.contains(code) { event.type = .flagsChanged }
        event.flags = withDeviceBits(flags)
        event.post(tap: .cghidEventTap)
    }

    /// 补上区分左右键的设备位（IOKit 的 NX_DEVICEL*KEYMASK），与真实键盘按左侧修饰键时一致。
    /// Citrix 等客户端靠这些位决定发左键还是右键给远程，只有通用位时当作没按，大写和 | 等上档符号会丢 Shift。
    private static func withDeviceBits(_ flags: CGEventFlags) -> CGEventFlags {
        var result = flags
        if flags.contains(.maskControl) { result.insert(CGEventFlags(rawValue: 0x01)) }
        if flags.contains(.maskShift) { result.insert(CGEventFlags(rawValue: 0x02)) }
        if flags.contains(.maskAlternate) { result.insert(CGEventFlags(rawValue: 0x20)) }
        return result
    }
}
