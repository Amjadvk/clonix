import Foundation
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import simd
import SwiftUI

/// Everything that decides how a clone's icon looks.
struct IconStyle {
    var mode: TintMode
    var color: NSColor
    var mark: MarkStyle = .keep
    var markColor: NSColor = .white
    var metal: Metal = .gold
    var markMetal: Metal = .gold

    var isIdentity: Bool { mode == .none && mark == .keep }
}

extension CloneConfig {
    var iconStyle: IconStyle {
        IconStyle(mode: tintMode, color: NSColor(tintColor), mark: markStyle, markColor: NSColor(markColor),
                  metal: metal, markMetal: markMetal)
    }
}

/// Recolors an app icon and produces a fresh `.icns` file.
///
/// The source icon is taken from `NSWorkspace` (the icon macOS actually
/// displays), which correctly resolves modern apps whose icon lives in a
/// compiled `Assets.car` asset catalog rather than a loose `.icns`.
enum IconProcessor {
    enum IconError: LocalizedError {
        case sourceIconMissing
        case renderFailed
        case iconutilFailed(String)

        var errorDescription: String? {
            switch self {
            case .sourceIconMissing: return "Could not read the source app's icon."
            case .renderFailed: return "Failed to render the recolored icon."
            case .iconutilFailed(let s): return "iconutil failed: \(s)"
            }
        }
    }

    /// The icon macOS displays for a bundle, as a high-resolution CGImage.
    static func sourceIcon(for appURL: URL, pixels: Int = 1024) -> CGImage? {
        let image = NSWorkspace.shared.icon(forFile: appURL.path)
        var rect = NSRect(x: 0, y: 0, width: pixels, height: pixels)
        if let cg = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
            return cg
        }
        // Fallback: pull the largest bitmap representation.
        let reps = image.representations.compactMap { $0 as? NSBitmapImageRep }
        if let best = reps.max(by: { $0.pixelsWide < $1.pixelsWide }), let cg = best.cgImage {
            return cg
        }
        return nil
    }

    /// Apply the chosen style to a CGImage: the body tint first, then the gold
    /// finish and/or the white-artwork recolour.
    static func recolor(_ cgImage: CGImage, style: IconStyle) -> CGImage? {
        if style.isIdentity { return cgImage }
        let tinted = style.mode.usesColor ? (tint(cgImage, mode: style.mode, color: style.color) ?? cgImage) : cgImage
        if style.mode != .metal && style.mark == .keep { return tinted }
        return finish(original: cgImage, tinted: tinted, style: style) ?? tinted
    }

    /// The colour-filter tints (hue, monochrome, overlay).
    private static func tint(_ cgImage: CGImage, mode: TintMode, color: NSColor) -> CGImage? {
        if !mode.usesColor { return cgImage }

        let context = CIContext(options: nil)
        let input = CIImage(cgImage: cgImage)
        var output: CIImage?

        let rgb = color.usingColorSpace(.sRGB) ?? color
        let ciColor = CIColor(red: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent)

        switch mode {
        case .none, .metal:
            output = input
        case .hue:
            let filter = CIFilter.hueAdjust()
            filter.inputImage = input
            filter.angle = Float(hueAngle(of: rgb))
            output = filter.outputImage
        case .monochrome:
            let filter = CIFilter.colorMonochrome()
            filter.inputImage = input
            filter.color = ciColor
            filter.intensity = 1.0
            output = filter.outputImage
        case .overlay:
            let colorImage = CIImage(color: ciColor).cropped(to: input.extent)
            let blend = CIFilter.multiplyCompositing()
            blend.inputImage = colorImage
            blend.backgroundImage = input
            output = blend.outputImage
        }

        guard let result = output,
              let cg = context.createCGImage(result, from: input.extent)
        else { return nil }
        return cg
    }

    // MARK: - Metal and white-artwork pass

    private static func rgb(_ h: UInt32) -> SIMD3<Double> {
        SIMD3(Double((h >> 16) & 255), Double((h >> 8) & 255), Double(h & 255)) / 255
    }

    /// Colour of a metal's gradient at `t` (0…1 along the diagonal).
    private static func shade(_ stops: [(Double, SIMD3<Double>)], at t: Double) -> SIMD3<Double> {
        let t = min(max(t, 0), 1)
        for i in 1..<stops.count where t <= stops[i].0 {
            let (a, ca) = stops[i - 1], (b, cb) = stops[i]
            return ca + (cb - ca) * ((t - a) / (b - a))
        }
        return stops[stops.count - 1].1
    }

    /// Cheap deterministic noise in -1…1.
    @inline(__always) private static func noise(_ n: Int) -> Double {
        var x = UInt32(truncatingIfNeeded: n &* 374761393 &+ 668265263)
        x = (x ^ (x >> 13)) &* 1274126177
        return Double(x ^ (x >> 16)) / Double(UInt32.max) * 2 - 1
    }

    /// Faint horizontal brushing, scaled to the image so it reads the same at
    /// every icon size and never shows as banding at 16–32 px.
    @inline(__always) private static func brush(x: Int, y: Int, size: Int) -> Double {
        let row = y * 1024 / max(size, 1)
        let streak = noise(row) * 0.6 + noise(row / 3 + 7919) * 0.4
        return 1 + streak * 0.035 + noise(y &* 9973 &+ x) * 0.008
    }

    private static func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(max((x - e0) / (e1 - e0), 0), 1)
        return t * t * (3 - 2 * t)
    }

    private static func rgbaBuffer(_ image: CGImage, width: Int, height: Int) -> CGContext? {
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx
    }

    /// Per-pixel pass. The icon is split into its "mark" (white/near-white,
    /// low-saturation artwork) and its "body" (everything else), with a soft
    /// edge between them so anti-aliasing survives. The split is always taken
    /// from the ORIGINAL icon, so it is the same whatever tint was applied.
    private static func finish(original: CGImage, tinted: CGImage, style: IconStyle) -> CGImage? {
        let w = original.width, h = original.height
        guard let oc = rgbaBuffer(original, width: w, height: h),
              let tc = rgbaBuffer(tinted, width: w, height: h),
              let op = oc.data?.bindMemory(to: UInt8.self, capacity: w * h * 4),
              let tp = tc.data?.bindMemory(to: UInt8.self, capacity: w * h * 4)
        else { return nil }

        @inline(__always) func px(_ p: UnsafeMutablePointer<UInt8>, _ i: Int) -> (SIMD3<Double>, Double) {
            let a = Double(p[i + 3]) / 255
            guard a > 0 else { return (.zero, 0) }
            return (SIMD3(Double(p[i]), Double(p[i + 1]), Double(p[i + 2])) / 255 / a, a)
        }
        @inline(__always) func markWeight(_ c: SIMD3<Double>) -> Double {
            let mx = max(c.x, c.y, c.z), mn = min(c.x, c.y, c.z)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            return smoothstep(0.35, 0.12, sat) * smoothstep(0.55, 0.85, mx)
        }
        @inline(__always) func luma(_ c: SIMD3<Double>) -> Double { 0.299 * c.x + 0.587 * c.y + 0.114 * c.z }

        // Average brightness of body and mark, so shading is applied relative
        // to each region rather than darkening or blowing it out.
        var bodySum = 0.0, bodyW = 0.0, markSum = 0.0, markW = 0.0
        for i in stride(from: 0, to: w * h * 4, by: 16) {   // every 4th pixel is plenty
            let (c, a) = px(op, i)
            guard a > 0.5 else { continue }
            let m = markWeight(c), l = luma(c)
            bodySum += l * (1 - m); bodyW += 1 - m
            markSum += l * m; markW += m
        }
        let bodyRef = bodyW > 0 ? max(bodySum / bodyW, 0.05) : 0.5
        let markRef = markW > 0 ? max(markSum / markW, 0.05) : 1

        let markRGB: SIMD3<Double> = {
            let c = style.markColor.usingColorSpace(.sRGB) ?? style.markColor
            return SIMD3(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
        }()
        let span = Double(w + h)
        let bodyStops = style.metal.stops.map { ($0.0, rgb($0.1)) }
        let markStops = style.markMetal.stops.map { ($0.0, rgb($0.1)) }

        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                let (o, a) = px(op, i)
                guard a > 0.004 else { continue }
                let (t, _) = px(tp, i)
                let m = markWeight(o)
                let l = luma(o)
                // Row 0 of the buffer is the top of the icon, so the sheen runs
                // from top-left to bottom-right.
                let diag = (Double(x) + Double(y)) / span

                var body = t
                if style.mode == .metal {
                    body = shade(bodyStops, at: diag) * min(max(l / bodyRef, 0.75), 1.2)
                        * brush(x: x, y: y, size: h)
                }
                var mark = t
                switch style.mark {
                case .keep: break
                case .metal:
                    mark = shade(markStops, at: 1 - diag) * min(max(l / markRef, 0.75), 1.2)
                        * brush(x: x, y: y, size: h)
                case .color: mark = markRGB * min(max(l / markRef, 0.7), 1.25)
                }

                var c = body + (mark - body) * m
                c = simd_clamp(c, SIMD3(repeating: 0), SIMD3(repeating: 1)) * a * 255
                tp[i] = UInt8(c.x.rounded()); tp[i + 1] = UInt8(c.y.rounded()); tp[i + 2] = UInt8(c.z.rounded())
            }
        }
        return tc.makeImage()
    }

    private static func hueAngle(of color: NSColor) -> Double {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        (color.usingColorSpace(.deviceRGB) ?? color).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return Double(h) * 2 * Double.pi
    }

    /// Build an in-memory recolored preview for the UI (no file written).
    static func preview(for appURL: URL, style: IconStyle, size: Int = 128) -> NSImage? {
        guard let base = sourceIcon(for: appURL, pixels: 512) else { return nil }
        let recolored = recolor(base, style: style) ?? base
        guard let scaled = resize(recolored, to: size) else { return nil }
        return NSImage(cgImage: scaled, size: NSSize(width: size, height: size))
    }

    /// Produce a (optionally recolored) `.icns` at `destination` from the app's
    /// displayed icon. `scratchDir` is a working directory for the .iconset.
    static func writeICNS(for appURL: URL,
                          style: IconStyle,
                          destination: URL,
                          scratchDir: URL) throws {
        guard let base = sourceIcon(for: appURL) else { throw IconError.sourceIconMissing }
        let final = recolor(base, style: style) ?? base

        let iconset = scratchDir.appendingPathComponent("icon.iconset", isDirectory: true)
        try? FileManager.default.removeItem(at: iconset)
        try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

        let specs: [(Int, Int, String)] = [
            (16, 1, "icon_16x16.png"), (16, 2, "icon_16x16@2x.png"),
            (32, 1, "icon_32x32.png"), (32, 2, "icon_32x32@2x.png"),
            (128, 1, "icon_128x128.png"), (128, 2, "icon_128x128@2x.png"),
            (256, 1, "icon_256x256.png"), (256, 2, "icon_256x256@2x.png"),
            (512, 1, "icon_512x512.png"), (512, 2, "icon_512x512@2x.png"),
        ]
        for (pt, scale, name) in specs {
            let px = pt * scale
            guard let scaled = resize(final, to: px) else { continue }
            try writePNG(scaled, to: iconset.appendingPathComponent(name))
        }

        let result = Shell.run(Shell.iconutil, ["-c", "icns", iconset.path, "-o", destination.path])
        if !result.ok { throw IconError.iconutilFailed(result.stderr) }
        try? FileManager.default.removeItem(at: iconset)
    }

    private static func resize(_ image: CGImage, to pixels: Int) -> CGImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: pixels, height: pixels,
            bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        return ctx.makeImage()
    }

    private static func writePNG(_ image: CGImage, to url: URL) throws {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw IconError.renderFailed
        }
        try data.write(to: url)
    }
}
