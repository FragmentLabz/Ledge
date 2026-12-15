import AppKit
import CoreImage

extension NSImage {
    /// The main colour of a picture, picked so it looks good on a black island.
    ///
    /// We shrink the image to 24x24, then average the pixels - but colourful pixels
    /// count much more than greys and blacks, so a mostly-dark cover with a red logo
    /// gives red, not a muddy brown.
    func accentColour() -> NSColor? {
        let side = 24
        guard let cgImage = cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(
                  data: nil,
                  width: side,
                  height: side,
                  bitsPerComponent: 8,
                  bytesPerRow: side * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: side * side * 4)

        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, total: CGFloat = 0
        for i in 0..<(side * side) {
            let red = CGFloat(pixels[i * 4]) / 255
            let green = CGFloat(pixels[i * 4 + 1]) / 255
            let blue = CGFloat(pixels[i * 4 + 2]) / 255
            let brightest = max(red, green, blue)
            let darkest = min(red, green, blue)
            let saturation = brightest > 0 ? (brightest - darkest) / brightest : 0
            let weight = saturation * saturation * brightest + 0.001
            r += red * weight
            g += green * weight
            b += blue * weight
            total += weight
        }
        guard total > 0 else { return nil }

        let average = NSColor(srgbRed: r / total, green: g / total, blue: b / total, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        average.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        // A bit punchier, and never too dark to see on black.
        return NSColor(hue: hue, saturation: min(saturation * 1.2, 1), brightness: max(brightness, 0.8), alpha: 1)
    }
}

extension NSImage {
    /// The cover's main colours (up to `maxColours`), darkest first, for gradients.
    ///
    /// How: shrink the cover to 32x32, then sort every colourful pixel into one of 12
    /// "hue buckets" (reds, oranges, yellows, ... like slices of a colour wheel). The
    /// buckets holding the most colour win, and each one's average becomes a colour.
    /// Greys, whites and near-blacks are skipped, so they can't drown out the real colours.
    func palette(maxColours: Int = 3) -> [NSColor] {
        let side = 32
        guard let cgImage = cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(
                  data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return []
        }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return [] }
        let pixels = data.bindMemory(to: UInt8.self, capacity: side * side * 4)

        struct Bucket { var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, weight: CGFloat = 0 }
        var buckets = [Bucket](repeating: Bucket(), count: 12)
        var total: CGFloat = 0

        for i in 0..<(side * side) {
            let r = CGFloat(pixels[i * 4]) / 255
            let g = CGFloat(pixels[i * 4 + 1]) / 255
            let b = CGFloat(pixels[i * 4 + 2]) / 255
            let brightest = max(r, g, b)
            let darkest = min(r, g, b)
            let spread = brightest - darkest
            let saturation = brightest > 0 ? spread / brightest : 0
            guard brightest > 0.15, saturation > 0.2 else { continue } // skip greys and near-black

            // Which slice of the colour wheel (0...1) this pixel is in.
            var hue: CGFloat
            if brightest == r {
                hue = (g - b) / spread
            } else if brightest == g {
                hue = (b - r) / spread + 2
            } else {
                hue = (r - g) / spread + 4
            }
            hue /= 6
            if hue < 0 { hue += 1 }

            let weight = saturation * brightest
            let index = min(Int(hue * 12), 11)
            buckets[index].r += r * weight
            buckets[index].g += g * weight
            buckets[index].b += b * weight
            buckets[index].weight += weight
            total += weight
        }
        guard total > 0 else { return [] }

        // Biggest buckets first; ignore tiny ones (a few stray pixels).
        let chosen = buckets
            .filter { $0.weight > total * 0.04 }
            .sorted { $0.weight > $1.weight }
            .prefix(maxColours)

        var colours = chosen.map { bucket -> NSColor in
            let average = NSColor(srgbRed: bucket.r / bucket.weight, green: bucket.g / bucket.weight,
                                  blue: bucket.b / bucket.weight, alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            average.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
            // Bright enough to see on black.
            return NSColor(hue: h, saturation: min(s * 1.15, 1), brightness: max(v, 0.75), alpha: 1)
        }

        // Only one colour? Fade it into a lighter version of itself so it's still a gradient.
        if colours.count == 1, let only = colours.first {
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, a: CGFloat = 0
            only.getHue(&h, saturation: &s, brightness: &v, alpha: &a)
            colours.append(NSColor(hue: h, saturation: s * 0.45, brightness: 1, alpha: 1))
        }

        // Darkest first, so bars go from deep at the bottom to bright at the top.
        return colours.sorted { $0.brightnessComponent < $1.brightnessComponent }
    }
}

extension NSImage {
    /// A copy no bigger than `maxPixels` on its longest side. Covers can be 3000x3000;
    /// the island never shows them bigger than about 130 pixels, so there's no point keeping that.
    func shrunk(to maxPixels: Int) -> NSImage? {
        guard let cgImage = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let longest = max(cgImage.width, cgImage.height)
        guard longest > maxPixels else { return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height)) }
        let scale = CGFloat(maxPixels) / CGFloat(longest)
        let width = max(1, Int(CGFloat(cgImage.width) * scale))
        let height = max(1, Int(CGFloat(cgImage.height) * scale))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let small = context.makeImage() else { return nil }
        return NSImage(cgImage: small, size: NSSize(width: width, height: height))
    }

    /// A small, punchier copy for painting the bars and lyrics with ("Album artwork"),
    /// so dark covers still show up on black. Done once per song instead of every frame.
    func tintVersion() -> NSImage? {
        guard let small = shrunk(to: 160),
              let cgImage = small.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let filter = CIFilter(name: "CIColorControls") else { return nil }
        filter.setValue(CIImage(cgImage: cgImage), forKey: kCIInputImageKey)
        filter.setValue(1.3, forKey: kCIInputSaturationKey)
        filter.setValue(0.08, forKey: kCIInputBrightnessKey)
        guard let output = filter.outputImage,
              let result = Self.ciContext.createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: result, size: small.size)
    }

    private static let ciContext = CIContext()
}

/// Everything Ledge works out from one album cover. Made on a background thread,
/// so a big cover arriving never makes the island stutter.
struct ArtworkLook {
    /// For showing the cover itself (small enough to draw cheaply).
    let image: NSImage
    /// For "Album artwork" bars and lyrics.
    let tint: NSImage?
    let accent: NSColor?
    let palette: [NSColor]

    init?(_ original: NSImage) {
        guard let image = original.shrunk(to: 256) else { return nil }
        self.image = image
        tint = image.tintVersion()
        accent = image.accentColour()
        palette = image.palette()
    }
}
