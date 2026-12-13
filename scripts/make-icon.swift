#!/usr/bin/env swift
// Draws the Moon play icon: a warm rounded play mark with a crescent bite on the
// night background, clipped to the macOS squircle, and packs AppIcon.icns.
// Usage: swift scripts/make-icon.swift <AppIcon.icns> [preview.png]
import AppKit
import CoreGraphics
import Foundation

let args = CommandLine.arguments
guard args.count >= 2 else {
    fputs("usage: make-icon.swift <AppIcon.icns> [preview.png]\n", stderr)
    exit(1)
}

let output = URL(fileURLWithPath: args[1])
let preview = args.count >= 3 ? URL(fileURLWithPath: args[2]) : nil

func srgb(_ hex: UInt32) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xff) / 255
    let g = CGFloat((hex >> 8) & 0xff) / 255
    let b = CGFloat(hex & 0xff) / 255
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    return CGColor(colorSpace: space, components: [r, g, b, 1])!
}

func png(_ pixels: Int) -> Data {
    let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fputs("could not make a bitmap\n", stderr)
        exit(1)
    }
    ctx.setAllowsAntialiasing(true)
    ctx.interpolationQuality = .high
    draw(ctx, CGFloat(pixels))
    guard let image = ctx.makeImage() else {
        fputs("could not read the bitmap\n", stderr)
        exit(1)
    }
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fputs("could not encode png\n", stderr)
        exit(1)
    }
    return data
}

func draw(_ ctx: CGContext, _ size: CGFloat) {
    let s = size / 1024
    let night = srgb(0x121317)
    let amber = srgb(0xE8964A)
    ctx.saveGState()
    // SVG coordinates: y grows downward. The bitmap's outer corners stay clear.
    ctx.translateBy(x: 0, y: size)
    ctx.scaleBy(x: s, y: -s)
    ctx.addPath(squircle())
    ctx.clip()
    ctx.setFillColor(night)
    ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    ctx.saveGState()
    ctx.addPath(playMark())
    ctx.clip()
    ctx.setFillColor(amber)
    ctx.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    // The circle is the mask's black bite. Paint the night color back over the overlap.
    ctx.setFillColor(night)
    ctx.fillEllipse(in: CGRect(x: 211.1 - 236, y: 512 - 236, width: 472, height: 472))
    ctx.restoreGState()
    ctx.restoreGState()
}

/// macOS squircle. Same cubics as the icon mask, so 16 px and 1024 px share one outline.
func squircle() -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 512, y: 0))
    path.addCurve(to: CGPoint(x: 960.2, y: 63.8), control1: CGPoint(x: 773.6, y: 0), control2: CGPoint(x: 896.4, y: 0))
    path.addCurve(to: CGPoint(x: 1024, y: 512), control1: CGPoint(x: 1024, y: 127.6), control2: CGPoint(x: 1024, y: 250.4))
    path.addCurve(to: CGPoint(x: 960.2, y: 960.2), control1: CGPoint(x: 1024, y: 773.6), control2: CGPoint(x: 1024, y: 896.4))
    path.addCurve(to: CGPoint(x: 512, y: 1024), control1: CGPoint(x: 896.4, y: 1024), control2: CGPoint(x: 773.6, y: 1024))
    path.addCurve(to: CGPoint(x: 63.8, y: 960.2), control1: CGPoint(x: 250.4, y: 1024), control2: CGPoint(x: 127.6, y: 1024))
    path.addCurve(to: CGPoint(x: 0, y: 512), control1: CGPoint(x: 0, y: 896.4), control2: CGPoint(x: 0, y: 773.6))
    path.addCurve(to: CGPoint(x: 63.8, y: 63.8), control1: CGPoint(x: 0, y: 250.4), control2: CGPoint(x: 0, y: 127.6))
    path.addCurve(to: CGPoint(x: 512, y: 0), control1: CGPoint(x: 127.6, y: 0), control2: CGPoint(x: 250.4, y: 0))
    path.closeSubpath()
    return path
}

/// Rounded play mark. Arc flags match the source: small arc, negative sweep.
func playMark() -> CGPath {
    let path = CGMutablePath()
    let top = CGPoint(x: 448.2, y: 287.8)
    let upper = CGPoint(x: 305.5, y: 368.9)
    let lower = CGPoint(x: 305.5, y: 655.1)
    let bottom = CGPoint(x: 448.2, y: 736.2)
    let tipLower = CGPoint(x: 688.5, y: 593.1)
    let tipUpper = CGPoint(x: 688.5, y: 430.9)
    path.move(to: top)
    addSVGArc(path, from: top, radius: 94.4, large: false, sweep: false, to: upper)
    path.addLine(to: lower)
    addSVGArc(path, from: lower, radius: 94.4, large: false, sweep: false, to: bottom)
    path.addLine(to: tipLower)
    addSVGArc(path, from: tipLower, radius: 94.4, large: false, sweep: false, to: tipUpper)
    path.closeSubpath()
    return path
}

/// Endpoint-parameterized arc, drawn in the same y-down space as the source path.
func addSVGArc(_ path: CGMutablePath, from start: CGPoint, radius: CGFloat, large: Bool, sweep: Bool, to end: CGPoint) {
    var rx = abs(radius)
    var ry = abs(radius)
    let dx = (start.x - end.x) / 2
    let dy = (start.y - end.y) / 2
    let lam = (dx * dx) / (rx * rx) + (dy * dy) / (ry * ry)
    if lam > 1 {
        let scale = sqrt(lam)
        rx *= scale
        ry *= scale
    }
    let numer = rx * rx * ry * ry - rx * rx * dy * dy - ry * ry * dx * dx
    let denom = rx * rx * dy * dy + ry * ry * dx * dx
    var sq = denom > 0 && numer > 0 ? sqrt(numer / denom) : 0
    if large == sweep { sq = -sq }
    let cx = sq * rx * dy / ry + (start.x + end.x) / 2
    let cy = sq * -ry * dx / rx + (start.y + end.y) / 2
    func turn(_ ux: CGFloat, _ uy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> CGFloat {
        atan2(ux * vy - uy * vx, ux * vx + uy * vy)
    }
    let theta = turn(1, 0, (start.x - cx) / rx, (start.y - cy) / ry)
    var delta = turn((start.x - cx) / rx, (start.y - cy) / ry, (end.x - cx) / rx, (end.y - cy) / ry)
    if !sweep, delta > 0 { delta -= 2 * .pi }
    if sweep, delta < 0 { delta += 2 * .pi }
    let pieces = max(1, Int((abs(delta) / (.pi / 2)).rounded(.up)))
    let piece = delta / CGFloat(pieces)
    var angle = theta
    for _ in 0..<pieces {
        let next = angle + piece
        let k = (4 / 3) * tan(piece / 4)
        let p0 = CGPoint(x: cx + rx * cos(angle), y: cy + ry * sin(angle))
        let p3 = CGPoint(x: cx + rx * cos(next), y: cy + ry * sin(next))
        let c1 = CGPoint(x: p0.x - k * rx * sin(angle), y: p0.y + k * ry * cos(angle))
        let c2 = CGPoint(x: p3.x + k * rx * sin(next), y: p3.y - k * ry * cos(next))
        path.addCurve(to: p3, control1: c1, control2: c2)
        angle = next
    }
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

let iconsetRoot = FileManager.default.temporaryDirectory.appendingPathComponent("nightdeck-icon-\(UUID().uuidString)", isDirectory: true)
let iconset = iconsetRoot.appendingPathComponent("Nightdeck.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconsetRoot) }

for (name, pixels) in sizes {
    try png(pixels).write(to: iconset.appendingPathComponent(name))
}
if let preview {
    try png(1024).write(to: preview)
}

let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset.path, "-o", output.path]
try tool.run()
tool.waitUntilExit()
guard tool.terminationStatus == 0 else {
    fputs("iconutil failed\n", stderr)
    exit(tool.terminationStatus)
}
