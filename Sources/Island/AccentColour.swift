import AppKit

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
