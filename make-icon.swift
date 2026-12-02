// アプリのアイコン（1024px PNG）を描く。画面上部の「日ごとの件数の目盛り」を図案にしている。
import Cocoa

// 引数: 出力先の .iconset フォルダ
let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func c(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: a)
}

// 本体（macOS アイコンの標準グリッド: 824px 角・角丸 185px）
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = c(0x000000, 0.28); shadow.shadowBlurRadius = 28; shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set()
c(0xe9eaec).setFill(); shape.fill()
NSGraphicsContext.restoreGraphicsState()
NSGradient(starting: c(0xf7f7f8), ending: c(0xdcdee2))!.draw(in: shape, angle: -90)
c(0xffffff, 0.7).setStroke(); shape.lineWidth = 3; shape.stroke()

// 目盛りの基準線
let baseY: CGFloat = 330
c(0x111214).setFill()
NSBezierPath(rect: NSRect(x: 220, y: baseY - 6, width: 584, height: 12)).fill()
// 日ごとの棒（4本目が「今日」）
let heights: [CGFloat] = [150, 250, 120, 380, 200, 90]
let barW: CGFloat = 58, gap: CGFloat = (584 - 6 * 58) / 5
for (i, h) in heights.enumerated() {
    let x = 220 + CGFloat(i) * (barW + gap)
    let r = NSRect(x: x, y: baseY + 6, width: barW, height: h)
    (i == 3 ? c(0xff4f00) : c(0x111214, 0.85)).setFill()
    NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8).fill()
}
// 今日を指す三角
let tx = 220 + 3 * (barW + gap) + barW / 2
let tri = NSBezierPath()
tri.move(to: NSPoint(x: tx, y: baseY - 26)); tri.line(to: NSPoint(x: tx - 30, y: baseY - 80)); tri.line(to: NSPoint(x: tx + 30, y: baseY - 80)); tri.close()
c(0xff4f00).setFill(); tri.fill()
// 期限の点
c(0xff4f00).setFill()
NSBezierPath(ovalIn: NSRect(x: 220 + 5 * (barW + gap) + barW / 2 - 18, y: 760, width: 36, height: 36)).fill()

NSGraphicsContext.restoreGraphicsState()
let master = NSImage(size: NSSize(width: S, height: S)); master.addRepresentation(rep)
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
        NSGraphicsContext.current?.imageInterpolation = .high
        master.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        r.size = NSSize(width: base, height: base)
        let name = "icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
        try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outDir + "/" + name))
    }
}
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outDir + "/../icon-1024.png"))
print("wrote \(outDir)")
