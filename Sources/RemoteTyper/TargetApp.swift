import AppKit

/// 接收按键的 App，一般是 UU 远程。
enum TargetApp {
    /// 可选的 App：有界面的普通 App，不含本程序，按名称排列。
    static func candidates() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }
            .sorted { ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending }
    }

    /// 首次打开时默认选中的 App：名称或标识里带 UU 的。
    static func preferred(in apps: [NSRunningApplication]) -> NSRunningApplication? {
        apps.first { app in
            [app.localizedName, app.bundleIdentifier].contains { $0?.lowercased().contains("uu") == true }
        }
    }

    static func isRunning(_ pid: pid_t) -> Bool {
        pid != 0 && NSRunningApplication(processIdentifier: pid) != nil
    }

    static func isFrontmost(_ pid: pid_t) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    }

    /// 把 App 切到前台，最多等 1.5 秒。macOS 14 起激活是协作式的，本程序在前台时要先让出。
    static func activate(_ pid: pid_t) async -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        NSApp.yieldActivation(to: app)
        app.activate()
        for _ in 0..<30 {
            if isFrontmost(pid) { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }
}
