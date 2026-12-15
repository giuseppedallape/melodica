import SwiftUI
import UIKit

nonisolated enum ArtworkColor {
    /// The cover's liveliest colour (the average of its most saturated tenth, so a blue
    /// sky wins over beige sand), darkened enough for white text on top.
    static func background(of image: UIImage) -> Color? {
        guard let cgImage = image.cgImage else { return nil }
        let side = 12
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        struct HSB { var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0 }
        var colors: [HSB] = []
        for i in stride(from: 0, to: pixels.count, by: 4) {
            var c = HSB(), alpha: CGFloat = 0
            UIColor(red: CGFloat(pixels[i]) / 255, green: CGFloat(pixels[i + 1]) / 255, blue: CGFloat(pixels[i + 2]) / 255, alpha: 1)
                .getHue(&c.h, saturation: &c.s, brightness: &c.b, alpha: &alpha)
            // Near-black and near-white pixels say little about the cover's colour.
            if c.b > 0.15 { colors.append(c) }
        }
        guard !colors.isEmpty else { return Color(white: 0.2) }
        let vivid = colors.sorted { $0.s * $0.b > $1.s * $1.b }.prefix(max(colors.count / 10, 1))
        // Hue is circular: average it as an angle.
        let x = vivid.map { cos($0.h * 2 * .pi) }.reduce(0, +), y = vivid.map { sin($0.h * 2 * .pi) }.reduce(0, +)
        var hue = atan2(y, x) / (2 * .pi)
        if hue < 0 { hue += 1 }
        let saturation = vivid.map(\.s).reduce(0, +) / CGFloat(vivid.count)
        return Color(hue: hue, saturation: min(saturation, 0.85), brightness: saturation < 0.12 ? 0.3 : 0.5)
    }
}
