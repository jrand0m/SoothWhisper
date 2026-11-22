// Draws the SoothWhisper icon: a classic skeuomorphic rune stone carved with Ansuz (ᚨ), the rune of speech.
// Usage: swift make-icon.swift out.png
import AppKit
import CoreGraphics

let S: CGFloat = 1024
let cs = CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r/255, green: g/255, blue: b/255, alpha: a) }

// Stone silhouette: macOS-style squircle (superellipse), 824 pt body inside the 1024 canvas
func stonePath(inset: CGFloat = 0) -> CGPath {
    let p = CGMutablePath()
    let half = 412 * (1 - inset), n = 5.0
    for i in 0...360 {
        let t = Double(i) / 360 * 2 * .pi
        let cs_ = cos(t), sn = sin(t)
        let x = 512 + half * CGFloat(copysign(pow(abs(cs_), 2 / n), cs_))
        let y = 512 + half * CGFloat(copysign(pow(abs(sn), 2 / n), sn))
        if i == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
    }
    p.closeSubpath()
    return p
}

// Drop shadow + stone body
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: c(0, 0, 0, 0.5))
ctx.addPath(stonePath()); ctx.setFillColor(c(70, 74, 82)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(stonePath()); ctx.clip()
// base gradient (light top-left to dark bottom-right)
let grad = CGGradient(colorsSpace: cs, colors: [c(168, 174, 184), c(112, 118, 130), c(58, 62, 72)] as CFArray, locations: [0, 0.5, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 250, y: 950), end: CGPoint(x: 800, y: 80), options: [])
// speckled grain
srand48(7)
for _ in 0..<9000 {
    let x = CGFloat(drand48()) * S, y = CGFloat(drand48()) * S, r = CGFloat(drand48()) * 3.2 + 0.4
    let dark = drand48() < 0.55
    ctx.setFillColor(dark ? c(30, 34, 40, CGFloat(drand48()) * 0.35) : c(235, 240, 248, CGFloat(drand48()) * 0.22))
    ctx.fillEllipse(in: CGRect(x: x, y: y, width: r, height: r))
}
// mossy lichen patches
for (x, y, r) in [(220.0, 260.0, 70.0), (780.0, 230.0, 55.0), (840.0, 690.0, 45.0)] {
    let g = CGGradient(colorsSpace: cs, colors: [c(120, 150, 90, 0.35), c(120, 150, 90, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
}
// top gloss (classic Aqua-era sheen)
let gloss = CGGradient(colorsSpace: cs, colors: [c(255, 255, 255, 0.50), c(255, 255, 255, 0.0)] as CFArray, locations: [0, 1])!
ctx.addEllipse(in: CGRect(x: 150, y: 560, width: 724, height: 470)); ctx.clip()
ctx.drawLinearGradient(gloss, start: CGPoint(x: 512, y: 1050), end: CGPoint(x: 512, y: 560), options: [])
ctx.restoreGState()

// bevel rim
ctx.saveGState()
ctx.addPath(stonePath()); ctx.setStrokeColor(c(255, 255, 255, 0.55)); ctx.setLineWidth(5); ctx.strokePath()
ctx.addPath(stonePath(inset: 0.012)); ctx.setStrokeColor(c(20, 22, 28, 0.55)); ctx.setLineWidth(6); ctx.strokePath()
ctx.restoreGState()

// Ansuz rune ᚨ: vertical stave with two downward-sloping branches
let rune = CGMutablePath()
rune.move(to: CGPoint(x: 440, y: 235)); rune.addLine(to: CGPoint(x: 440, y: 790))          // stave
rune.move(to: CGPoint(x: 440, y: 790)); rune.addLine(to: CGPoint(x: 650, y: 690))          // upper branch
rune.move(to: CGPoint(x: 440, y: 650)); rune.addLine(to: CGPoint(x: 650, y: 550))          // lower branch

let fit = CGAffineTransform(translationX: -512, y: -512).concatenating(CGAffineTransform(scaleX: 0.82, y: 0.82)).concatenating(CGAffineTransform(translationX: 512 - 27, y: 512))
let runeFit = rune.copy(using: [fit])!

func stroke(_ color: CGColor, width: CGFloat, dx: CGFloat = 0, dy: CGFloat = 0, blur: CGFloat = 0) {
    ctx.saveGState()
    if blur > 0 { ctx.setShadow(offset: .zero, blur: blur, color: color) }
    ctx.translateBy(x: dx, y: dy)
    ctx.addPath(runeFit); ctx.setStrokeColor(color); ctx.setLineWidth(width * 0.85)
    ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.strokePath()
    ctx.restoreGState()
}
stroke(c(255, 255, 255, 0.55), width: 62, dx: 0, dy: -7)        // lower lip highlight
stroke(c(20, 22, 30, 1), width: 62)                              // carved groove
stroke(c(8, 10, 16, 1), width: 46, dx: 0, dy: 5)                 // deep inner shadow
stroke(c(120, 220, 255, 0.95), width: 20, blur: 38)              // soft glowing core
stroke(c(215, 245, 255, 1), width: 9)                            // hot center line

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
