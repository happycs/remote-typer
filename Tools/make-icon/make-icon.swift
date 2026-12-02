// 绘制 App 图标，输出 1024x1024 的 PNG：swift Tools/make-icon/make-icon.swift <输出.png>。由 make-icon.sh 调用
import AppKit

let size: CGFloat = 1024
guard
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
    let graphics = NSGraphicsContext(bitmapImageRep: rep)
else {
    fatalError("无法创建画布")
}
NSGraphicsContext.current = graphics
let context = graphics.cgContext

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func shadow(_ hex: UInt32, _ alpha: CGFloat, blur: CGFloat, y: CGFloat) -> NSShadow {
    let shadow = NSShadow()
    shadow.shadowColor = color(hex, alpha)
    shadow.shadowBlurRadius = blur
    shadow.shadowOffset = NSSize(width: 0, height: y)
    return shadow
}

// 底板：macOS 图标网格，824 见方，四周留 100
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)
context.saveGState()
shadow(0x000000, 0.28, blur: 28, y: -12).set()
color(0x4F46E5).setFill()
bodyPath.fill()
context.restoreGState()
context.saveGState()
bodyPath.addClip()
NSGradient(colors: [color(0x38BDF8), color(0x3B82F6), color(0x6D28D9)], atLocations: [0, 0.45, 1], colorSpace: .sRGB)?
    .draw(in: body, angle: -60)
// 顶部高光
NSGradient(colors: [color(0xFFFFFF, 0.22), color(0xFFFFFF, 0)])?
    .draw(in: NSRect(x: 100, y: 560, width: 824, height: 364), angle: -90)
context.restoreGState()

// 键帽：先画深色底座，再画亮面
let cap = NSRect(x: 262, y: 236, width: 450, height: 450)
context.saveGState()
shadow(0x1E1B4B, 0.45, blur: 40, y: -22).set()
color(0xC7D2FE).setFill()
NSBezierPath(roundedRect: cap, xRadius: 96, yRadius: 96).fill()
context.restoreGState()
let top = NSRect(x: cap.minX + 26, y: cap.minY + 44, width: cap.width - 52, height: cap.height - 64)
NSGradient(colors: [color(0xFFFFFF), color(0xEEF2FF)])?
    .draw(in: NSBezierPath(roundedRect: top, xRadius: 76, yRadius: 76), angle: -90)

// 键帽上的字：左上 A，右下 中
func draw(_ text: String, font: NSFont, color textColor: NSColor, center: NSPoint) {
    let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: textColor])
    let size = string.size()
    string.draw(at: NSPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
}
draw(
    "A", font: .systemFont(ofSize: 190, weight: .bold), color: color(0x1E3A8A),
    center: NSPoint(x: top.minX + 128, y: top.maxY - 118))
draw(
    "中", font: .systemFont(ofSize: 176, weight: .heavy), color: color(0x6D28D9),
    center: NSPoint(x: top.maxX - 128, y: top.minY + 120))

// 右上角发送箭头：橙色圆底加白色斜向箭头
let badgeCenter = NSPoint(x: 724, y: 724)
let radius: CGFloat = 118
context.saveGState()
shadow(0x1E1B4B, 0.35, blur: 24, y: -8).set()
color(0xF97316).setFill()
NSBezierPath(
    ovalIn: NSRect(x: badgeCenter.x - radius, y: badgeCenter.y - radius, width: 2 * radius, height: 2 * radius)
).fill()
context.restoreGState()
let arrow = NSBezierPath()
arrow.lineWidth = 30
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
let d: CGFloat = 50
arrow.move(to: NSPoint(x: badgeCenter.x - d, y: badgeCenter.y - d))
arrow.line(to: NSPoint(x: badgeCenter.x + d, y: badgeCenter.y + d))
arrow.move(to: NSPoint(x: badgeCenter.x - 12, y: badgeCenter.y + d))
arrow.line(to: NSPoint(x: badgeCenter.x + d, y: badgeCenter.y + d))
arrow.line(to: NSPoint(x: badgeCenter.x + d, y: badgeCenter.y - 12))
NSColor.white.setStroke()
arrow.stroke()

NSGraphicsContext.current = nil
guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("无法编码 PNG") }
try png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
