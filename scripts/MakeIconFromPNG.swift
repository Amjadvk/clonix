// Builds an AppIcon.icns from a source PNG (aspect-fit onto a square canvas,
// no distortion), generating all standard icon sizes.
// Usage: swift MakeIconFromPNG.swift <source.png> <output.icns>
import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count > 2 else {
    FileHandle.standardError.write("usage: MakeIconFromPNG <source.png> <output.icns>\n".data(using: .utf8)!)
    exit(2)
}
let srcPath = args[1]
let outPath = args[2]

guard let src = NSImage(contentsOfFile: srcPath),
      let srcCG = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    FileHandle.standardError.write("error: could not read \(srcPath)\n".data(using: .utf8)!)
    exit(1)
}

// Draw the source aspect-fit and centered onto a square transparent canvas.
func squareMaster(_ image: CGImage, side: Int) -> CGImage? {
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                              bytesPerRow: 0, space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.interpolationQuality = .high
    let iw = CGFloat(image.width), ih = CGFloat(image.height)
    let scale = min(CGFloat(side) / iw, CGFloat(side) / ih)
    let w = iw * scale, h = ih * scale
    let x = (CGFloat(side) - w) / 2, y = (CGFloat(side) - h) / 2
    ctx.draw(image, in: CGRect(x: x, y: y, width: w, height: h))
    return ctx.makeImage()
}

func resize(_ image: CGImage, to px: Int) -> CGImage? {
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8,
                              bytesPerRow: 0, space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: px, height: px))
    return ctx.makeImage()
}

func writePNG(_ image: CGImage, _ url: URL) {
    let rep = NSBitmapImageRep(cgImage: image)
    if let data = rep.representation(using: .png, properties: [:]) { try? data.write(to: url) }
}

guard let master = squareMaster(srcCG, side: 1024) else {
    FileHandle.standardError.write("error: failed to build square master\n".data(using: .utf8)!)
    exit(1)
}

let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("clonix-logo.iconset")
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
    if let img = resize(master, to: px) { writePNG(img, tmp.appendingPathComponent(name)) }
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", tmp.path, "-o", outPath]
try? proc.run()
proc.waitUntilExit()
try? FileManager.default.removeItem(at: tmp)
print("Wrote \(outPath) (status \(proc.terminationStatus))")
