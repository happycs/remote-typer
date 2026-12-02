import Carbon

/// 本机 Mac 的输入法。拼音输入法会拦截合成的按键，发送期间临时切到英文键盘。
final class MacInputSource {
    private var previous: TISInputSource?

    /// 切到英文键盘，记下原来的输入法；已经是英文时什么也不做。
    ///
    /// 切换是异步的，豆包等第三方输入法要由它自己的进程完成。没切完就打字，开头的字母会进入拼音，
    /// 随后的空格被当作上屏键吃掉（实测 `grep -ahE` 变成 `grep-ahE`）。所以等到确认切换完成，
    /// 再多等一会儿让输入法收尾，最多等 1 秒。
    func switchToASCII() async {
        let current = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        let ascii = TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
        let asciiID = Self.identifier(of: ascii)
        guard Self.identifier(of: current) != asciiID else { return }
        previous = current
        TISSelectInputSource(ascii)
        for _ in 0..<50 {
            if Self.identifier(of: TISCopyCurrentKeyboardInputSource().takeRetainedValue()) == asciiID { break }
            try? await Task.sleep(for: .milliseconds(20))
        }
        try? await Task.sleep(for: .milliseconds(150))
    }

    /// 恢复发送前的输入法。
    func restore() {
        guard let previous else { return }
        TISSelectInputSource(previous)
        self.previous = nil
    }

    private static func identifier(of source: TISInputSource) -> String {
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return "" }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }
}
