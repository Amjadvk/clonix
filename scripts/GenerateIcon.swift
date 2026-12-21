// Generates Clonix's own AppIcon.icns.
// Usage: swift GenerateIcon.swift <output.icns>
import AppKit
import CoreGraphics

let args = CommandLine.arguments
let outPath = args.count > 1 ? args[1] : "AppIcon.icns"

func draw(size: Int) -> CGImage? {
    let s = CGFloat(size)
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                              bytesPerRow: 0, space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }

    // Rounded-rect background with a diagonal gradient.
    let inset = s * 0.06
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = s * 0.22
    let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    ctx.addPath(path)
    ctx.clip()

    let colors = [
        CGColor(red: 0.72, green: 0.94, blue: 0.20, alpha: 1),  // bright lime
        CGColor(red: 0.22, green: 0.70, blue: 0.18, alpha: 1)   // deep green
    ] as CFArray
    if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])
    }

    // Two overlapping rounded squares: the "clone" motif.
    func square(_ origin: CGPoint, _ side: CGFloat, fill: CGColor, stroke: CGColor?, lw: CGFloat) {
        let r = CGRect(x: origin.x, y: origin.y, width: side, height: side)
        let p = CGPath(roundedRect: r, cornerWidth: side * 0.22, cornerHeight: side * 0.22, transform: nil)
        ctx.addPath(p); ctx.setFillColor(fill); ctx.fillPath()
        if let stroke {
            ctx.addPath(p); ctx.setStrokeColor(stroke); ctx.setLineWidth(lw); ctx.strokePath()
        }
    }
    let side = s * 0.36
    // Back square (semi-transparent).
    square(CGPoint(x: s * 0.28, y: s * 0.36), side, fill: CGColor(gray: 1, alpha: 0.30), stroke: nil, lw: 0)
    // Front square (solid white).
    square(CGPoint(x: s * 0.40, y: s * 0.24), side, fill: CGColor(gray: 1, alpha: 0.95), stroke: nil, lw: 0)

    // A subtle "+" on the front square.
    let cx = s * 0.40 + side / 2
    let cy = s * 0.24 + side / 2
    let arm = side * 0.26
    let t = s * 0.028
    ctx.setFillColor(CGColor(red: 0.28, green: 0.62, blue: 0.14, alpha: 1))
    ctx.fill(CGRect(x: cx - t/2, y: cy - arm, width: t, height: arm * 2))
    ctx.fill(CGRect(x: cx - arm, y: cy - t/2, width: arm * 2, height: t))

    return ctx.makeImage()
}

func writePNG(_ image: CGImage, _ url: URL) {
    let rep = NSBitmapImageRep(cgImage: image)
    if let data = rep.representation(using: .png, properties: [:]) {
        try? data.write(to: url)
    }
}

let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("clonix.iconset")
try? FileManager.default.removeItem(at: tmp)
try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

let specs: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"),
]
for (px, name) in specs {
    if let img = draw(size: px) { writePNG(img, tmp.appendingPathComponent(name)) }
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tmp.path, "-o", outPath]
try? proc.run()
proc.waitUntilExit()
print("Wrote \(outPath) (status \(proc.terminationStatus))")
