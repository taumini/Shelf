import AppKit
import Foundation

// 生成 1024x1024 应用图标：靛蓝圆角底 + 三本靠在一起的书（最右一本倾斜靠住）
// 用法：swift generate-icon.swift <输出 png 路径>

let outPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "AppIcon-1024.png"

let S: CGFloat = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(S), pixelsHigh: Int(S),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
    isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let cs = CGColorSpaceCreateDeviceRGB()

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> CGColor {
    CGColor(colorSpace: cs, components: [r, g, b, a])!
}

// MARK: 背景

let inset = S * 0.09
let bgRect = CGRect(x: inset, y: inset, width: S - inset * 2, height: S - inset * 2)
let radius = (S - inset * 2) * 0.225
let bgPath = CGPath(roundedRect: bgRect, cornerWidth: radius, cornerHeight: radius, transform: nil)

ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()
let gradient = CGGradient(colorsSpace: cs, colors: [
    rgba(0.13, 0.17, 0.44, 1),
    rgba(0.33, 0.36, 0.80, 1)
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient,
    start: CGPoint(x: bgRect.minX, y: bgRect.maxY),
    end: CGPoint(x: bgRect.maxX, y: bgRect.minY),
    options: [])
let hl = CGGradient(colorsSpace: cs, colors: [
    rgba(1, 1, 1, 0.14), rgba(1, 1, 1, 0)
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(hl,
    start: CGPoint(x: bgRect.midX, y: bgRect.maxY),
    end: CGPoint(x: bgRect.midX, y: bgRect.midY + 30),
    options: [])
ctx.restoreGState()

// MARK: 书

let baseY: CGFloat = 302
let spineRadius: CGFloat = 11

/// 画一本书的正面。rect 以 (0,0) 为左下角。
func drawBook(width: CGFloat, height: CGFloat, style: Int) {
    let rect = CGRect(x: 0, y: 0, width: width, height: height)
    let path = CGPath(roundedRect: rect, cornerWidth: spineRadius, cornerHeight: spineRadius, transform: nil)

    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()

    let body = [
        rgba(0.92, 0.93, 1.0, 1),
        rgba(1, 1, 1, 1),
        rgba(0.85, 0.88, 0.99, 1)
    ][style]
    ctx.setFillColor(body)
    ctx.fill(rect)

    // 顶部书页反光
    ctx.setFillColor(rgba(1, 1, 1, 0.92))
    ctx.fill(CGRect(x: 0, y: height - 14, width: width, height: 14))

    // 书脊装饰横线
    ctx.setStrokeColor(rgba(0.28, 0.32, 0.62, 0.24))
    ctx.setLineWidth(width * 0.072)
    ctx.setLineCap(.round)
    let lineCount = style == 1 ? 3 : 2
    let pad = width * 0.22
    for i in 0..<lineCount {
        let y = height * 0.60 + CGFloat(i) * width * 0.26
        guard y < height - 46 else { continue }
        ctx.move(to: CGPoint(x: pad, y: y))
        ctx.addLine(to: CGPoint(x: width - pad, y: y))
        ctx.strokePath()
    }
    ctx.restoreGState()
}

// 全部书本整体左移，修正视觉重心
ctx.saveGState()
ctx.translateBy(x: -17, y: 0)

// 两本竖直靠紧
ctx.saveGState()
ctx.translateBy(x: 300, y: baseY)
drawBook(width: 124, height: 310, style: 0)
ctx.restoreGState()

ctx.saveGState()
ctx.translateBy(x: 424, y: baseY)
drawBook(width: 150, height: 420, style: 1)
ctx.restoreGState()

// 最右一本向右倾斜，压在中间书上
let tiltAngle: CGFloat = 11 * .pi / 180
ctx.saveGState()
ctx.translateBy(x: 562, y: baseY + 132 * sin(tiltAngle) * 0.75)
ctx.rotate(by: -tiltAngle)
drawBook(width: 132, height: 352, style: 2)
ctx.restoreGState()

// 中间那本垂一条书签
ctx.saveGState()
let ribbonX: CGFloat = 424 + 150 - 46
let ribbonW: CGFloat = 18
let ribbonTop = baseY + 420 - 4
let ribbonBottom = ribbonTop - 112
let ribbonPath = CGMutablePath()
ribbonPath.move(to: CGPoint(x: ribbonX, y: ribbonTop))
ribbonPath.addLine(to: CGPoint(x: ribbonX + ribbonW, y: ribbonTop))
ribbonPath.addLine(to: CGPoint(x: ribbonX + ribbonW, y: ribbonBottom))
ribbonPath.addLine(to: CGPoint(x: ribbonX + ribbonW / 2, y: ribbonBottom - 14))
ribbonPath.addLine(to: CGPoint(x: ribbonX, y: ribbonBottom))
ribbonPath.closeSubpath()
ctx.addPath(ribbonPath)
ctx.setFillColor(rgba(0.98, 0.62, 0.30, 1))
ctx.fillPath()
ctx.restoreGState()

ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("PNG 编码失败\n".data(using: .utf8)!)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: outPath))
print("已生成 \(outPath)（\(Int(S))x\(Int(S))）")
