import AppKit

/// 盖在目标窗口上的半透明遮罩，拖动框选一块区域。
final class RegionPicker {
    private var window: NSWindow?

    /// - Parameters:
    ///   - frame: 目标窗口的位置（全局坐标，左上角为原点）。
    ///   - completion: 框选的区域（相对窗口左上角，单位为点）；按 Esc 取消时为 nil。
    func pick(over frame: CGRect, completion: @escaping (CGRect?) -> Void) {
        close()
        let cocoaFrame = WindowList.cocoaRect(frame)
        let window = OverlayWindow(contentRect: cocoaFrame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .screenSaver
        window.isReleasedWhenClosed = false
        let view = SelectionView(frame: CGRect(origin: .zero, size: cocoaFrame.size))
        view.onFinish = { [weak self] rect in
            self?.close()
            completion(rect)
        }
        window.contentView = view
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
    }

    private func close() {
        window?.orderOut(nil)
        window = nil
    }
}

private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

private final class SelectionView: NSView {
    var onFinish: ((CGRect?) -> Void)?
    private var start: CGPoint?
    private var selection: CGRect = .zero

    // 左上角为原点，与截图区域的坐标一致
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.4).setFill()
        bounds.fill()
        let hint = String(
            localized: "Drag a box around the 中/英 indicator in the lower-right corner. Press Esc to cancel.")
        (hint as NSString).draw(
            at: CGPoint(x: 16, y: 16),
            withAttributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white])
        guard selection.width > 0 else { return }
        NSColor.clear.setFill()
        selection.fill(using: .copy)
        NSColor.systemOrange.setStroke()
        let path = NSBezierPath(rect: selection)
        path.lineWidth = 2
        path.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        start = convert(event.locationInWindow, from: nil)
        selection = .zero
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let point = convert(event.locationInWindow, from: nil)
        selection = CGRect(
            x: min(start.x, point.x), y: min(start.y, point.y), width: abs(point.x - start.x),
            height: abs(point.y - start.y))
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard selection.width >= 4, selection.height >= 4 else { return }
        onFinish?(selection)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onFinish?(nil) }
    }
}
