import CoreGraphics
import Foundation
import ImageIO

/// Platform-agnostic sRGB color value (0.0 ... 1.0) suitable for `NeoifyCore` and Widget snapshots.
public struct RGBColor: Codable, Sendable, Equatable, Hashable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = Self.clampUnit(red)
        self.green = Self.clampUnit(green)
        self.blue = Self.clampUnit(blue)
    }

    public init(hue: Double, saturation: Double, lightness: Double) {
        let h = ((hue.truncatingRemainder(dividingBy: 1.0)) + 1.0).truncatingRemainder(dividingBy: 1.0)
        let s = Self.clampUnit(saturation)
        let l = Self.clampUnit(lightness)

        if s <= 0.0001 {
            self.init(red: l, green: l, blue: l)
            return
        }

        let q = l < 0.5 ? l * (1.0 + s) : l + s - l * s
        let p = 2.0 * l - q

        func hueToRGB(_ p: Double, _ q: Double, _ tInput: Double) -> Double {
            var t = tInput
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6.0 { return p + (q - p) * 6.0 * t }
            if t < 1.0 / 2.0 { return q }
            if t < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - t) * 6.0 }
            return p
        }

        self.init(
            red: hueToRGB(p, q, h + 1.0 / 3.0),
            green: hueToRGB(p, q, h),
            blue: hueToRGB(p, q, h - 1.0 / 3.0)
        )
    }

    /// Relative luminance per WCAG 2.1 (0.0 = black, 1.0 = white).
    public var relativeLuminance: Double {
        func linearize(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linearize(red) + 0.7152 * linearize(green) + 0.0722 * linearize(blue)
    }

    /// Converts to HSL components in `0.0 ... 1.0`.
    public var hsl: (hue: Double, saturation: Double, lightness: Double) {
        let maxC = max(red, green, blue)
        let minC = min(red, green, blue)
        let delta = maxC - minC
        let lightness = (maxC + minC) / 2.0

        guard delta > 0.0001 else {
            return (0, 0, lightness)
        }

        let saturation = lightness > 0.5
            ? delta / max(0.0001, 2.0 - maxC - minC)
            : delta / max(0.0001, maxC + minC)

        let hue: Double
        if maxC == red {
            hue = ((green - blue) / delta + (green < blue ? 6.0 : 0.0)) / 6.0
        } else if maxC == green {
            hue = ((blue - red) / delta + 2.0) / 6.0
        } else {
            hue = ((red - green) / delta + 4.0) / 6.0
        }

        return (hue, Self.clampUnit(saturation), Self.clampUnit(lightness))
    }

    /// Squared perceptual distance in weighted RGB space (0.0 ... ~3.0).
    public func perceptualDistance(to other: RGBColor) -> Double {
        let rMean = (red + other.red) * 0.5
        let dr = red - other.red
        let dg = green - other.green
        let db = blue - other.blue
        return sqrt((2.0 + rMean) * dr * dr + 4.0 * dg * dg + (3.0 - rMean) * db * db)
    }

    /// Circular hue distance in `0.0 ... 0.5`.
    public func hueDistance(to other: RGBColor) -> Double {
        let diff = abs(hsl.hue - other.hsl.hue)
        return min(diff, 1.0 - diff)
    }

    /// Mixes this color linearly toward `other` by `fraction` (`0 ... 1`).
    public func blended(with other: RGBColor, fraction: Double) -> RGBColor {
        let t = Self.clampUnit(fraction)
        return RGBColor(
            red: red + (other.red - red) * t,
            green: green + (other.green - green) * t,
            blue: blue + (other.blue - blue) * t
        )
    }

    /// Produces a softly tuned ambient color suited for light or dark immersive backgrounds.
    public func tunedForAmbient(isDarkMode: Bool) -> RGBColor {
        let (h, s, l) = hsl
        let targetSaturation = isDarkMode
            ? min(max(s, 0.24), 0.72)
            : min(max(s, 0.22), 0.62)
        let targetLightness = isDarkMode
            ? min(max(l, 0.20), 0.42)
            : min(max(l, 0.62), 0.80)
        return RGBColor(hue: h, saturation: targetSaturation, lightness: targetLightness)
    }

    /// Produces a vibrant yet readable accent color for controls, scrubbers, and highlights.
    public func tunedForAccent(isDarkMode: Bool) -> RGBColor {
        let (h, s, l) = hsl
        // If essentially grayscale, keep a refined neutral tint rather than inventing a random hue.
        if s < 0.08 {
            let neutralL = isDarkMode ? 0.72 : 0.34
            return RGBColor(hue: h, saturation: 0.06, lightness: neutralL)
        }
        let targetSaturation = isDarkMode
            ? min(max(s * 1.12, 0.52), 0.88)
            : min(max(s * 1.05, 0.48), 0.82)
        let targetLightness = isDarkMode
            ? min(max(l, 0.56), 0.70)
            : min(max(l, 0.34), 0.48)
        return RGBColor(hue: h, saturation: targetSaturation, lightness: targetLightness)
    }

    /// Produces a deep atmospheric base tone for dark or light layering.
    public func tunedForAmbientBase(isDarkMode: Bool) -> RGBColor {
        let (h, s, _) = hsl
        let targetSaturation = min(max(s * 0.65, 0.14), 0.48)
        let targetLightness = isDarkMode ? 0.11 : 0.92
        return RGBColor(hue: h, saturation: targetSaturation, lightness: targetLightness)
    }

    private static func clampUnit(_ value: Double) -> Double {
        max(0.0, min(1.0, value))
    }
}

/// Extracted multi-stop harmonic color palette from album/playlist/artist artwork.
public struct ArtworkPalette: Codable, Sendable, Equatable, Hashable {
    public let dominant: RGBColor
    public let secondary: RGBColor
    public let accent: RGBColor
    public let ambientBase: RGBColor

    public init(
        dominant: RGBColor,
        secondary: RGBColor,
        accent: RGBColor,
        ambientBase: RGBColor
    ) {
        self.dominant = dominant
        self.secondary = secondary
        self.accent = accent
        self.ambientBase = ambientBase
    }

    /// Default Spotify-inspired emerald & teal harmony used when artwork is absent or dynamic color is off.
    public static let defaultSpotify = ArtworkPalette(
        dominant: RGBColor(red: 0.11, green: 0.72, blue: 0.35),
        secondary: RGBColor(red: 0.08, green: 0.48, blue: 0.52),
        accent: RGBColor(red: 0.12, green: 0.84, blue: 0.38),
        ambientBase: RGBColor(red: 0.05, green: 0.14, blue: 0.11)
    )
}

/// Fast, deterministic CoreGraphics palette extractor with zero UI framework dependencies.
public enum ArtworkPaletteExtractor {
    private struct ColorBucket {
        var redSum: Double = 0
        var greenSum: Double = 0
        var blueSum: Double = 0
        var count: Int = 0

        var averageColor: RGBColor {
            guard count > 0 else { return RGBColor(red: 0.5, green: 0.5, blue: 0.5) }
            let inv = 1.0 / Double(count)
            return RGBColor(red: redSum * inv, green: greenSum * inv, blue: blueSum * inv)
        }
    }

    private struct RankedColor {
        let color: RGBColor
        let count: Int
        let score: Double
    }

    /// Extracts an `ArtworkPalette` from raw JPEG/PNG/WebP image bytes.
    public static func extract(from imageData: Data) -> ArtworkPalette? {
        guard !imageData.isEmpty else { return nil }
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(imageData as CFData, options as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 48
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary)
            ?? CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        return extract(from: cgImage)
    }

    /// Extracts an `ArtworkPalette` from a `CGImage` by downsampling to a compact 32x32 RGBA grid.
    public static func extract(from cgImage: CGImage) -> ArtworkPalette? {
        let sampleSize = 32
        let bytesPerPixel = 4
        let bytesPerRow = sampleSize * bytesPerPixel
        var pixelBuffer = [UInt8](repeating: 0, count: sampleSize * sampleSize * bytesPerPixel)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

        guard let context = CGContext(
            data: &pixelBuffer,
            width: sampleSize,
            height: sampleSize,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: sampleSize, height: sampleSize))

        // Quantize into 5-bit per channel buckets (32x32x32 space) for fast clustering.
        var chromaticBuckets: [Int: ColorBucket] = [:]
        var allBuckets: [Int: ColorBucket] = [:]
        var validPixels = 0

        for i in stride(from: 0, to: pixelBuffer.count, by: bytesPerPixel) {
            let alpha = pixelBuffer[i + 3]
            guard alpha >= 160 else { continue }

            let a = Double(alpha) / 255.0
            let r = min(1.0, (Double(pixelBuffer[i]) / 255.0) / max(a, 0.01))
            let g = min(1.0, (Double(pixelBuffer[i + 1]) / 255.0) / max(a, 0.01))
            let b = min(1.0, (Double(pixelBuffer[i + 2]) / 255.0) / max(a, 0.01))

            validPixels += 1
            let key = (Int(r * 15) << 8) | (Int(g * 15) << 4) | Int(b * 15)

            var allBucket = allBuckets[key] ?? ColorBucket()
            allBucket.redSum += r
            allBucket.greenSum += g
            allBucket.blueSum += b
            allBucket.count += 1
            allBuckets[key] = allBucket

            // Keep vibrant, non-extreme pixels in the primary pool.
            let color = RGBColor(red: r, green: g, blue: b)
            let (_, sat, light) = color.hsl
            if sat >= 0.14 && light >= 0.10 && light <= 0.90 {
                var chromaBucket = chromaticBuckets[key] ?? ColorBucket()
                chromaBucket.redSum += r
                chromaBucket.greenSum += g
                chromaBucket.blueSum += b
                chromaBucket.count += 1
                chromaticBuckets[key] = chromaBucket
            }
        }

        guard validPixels > 0 else { return nil }

        let primaryPool = chromaticBuckets.isEmpty ? allBuckets : chromaticBuckets
        let ranked = rankBuckets(primaryPool, totalPixels: validPixels)
        guard let topDominant = ranked.first else { return nil }

        let dominant = topDominant.color

        // Pick a visually distinct secondary color with sufficient perceptual & hue distance.
        let secondary: RGBColor
        if let distinct = ranked.dropFirst().first(where: { candidate in
            candidate.color.perceptualDistance(to: dominant) >= 0.42
                || candidate.color.hueDistance(to: dominant) >= 0.09
        }) {
            secondary = distinct.color
        } else {
            // Analogous harmonic companion when artwork is largely monochrome or single-tone.
            let (h, s, l) = dominant.hsl
            secondary = RGBColor(
                hue: h + 0.09,
                saturation: max(s * 0.82, 0.18),
                lightness: l > 0.5 ? max(0.28, l - 0.18) : min(0.68, l + 0.16)
            )
        }

        // Accent prefers the highest chroma candidate among top clusters so controls stay lively.
        let topAccentCandidate = ranked.prefix(6).max { lhs, rhs in
            accentScore(lhs) < accentScore(rhs)
        }?.color ?? dominant

        let accent = topAccentCandidate.tunedForAccent(isDarkMode: true)
        let ambientBase = dominant.tunedForAmbientBase(isDarkMode: true)

        return ArtworkPalette(
            dominant: dominant,
            secondary: secondary,
            accent: accent,
            ambientBase: ambientBase
        )
    }

    private static func rankBuckets(_ buckets: [Int: ColorBucket], totalPixels: Int) -> [RankedColor] {
        let total = Double(max(1, totalPixels))
        return buckets.values.map { bucket in
            let color = bucket.averageColor
            let (_, sat, light) = color.hsl
            let proportion = Double(bucket.count) / total
            let satWeight = 0.35 + pow(sat, 1.15) * 1.65
            let lightDistanceFromMid = abs(light - 0.48)
            let lightWeight = max(0.25, 1.0 - lightDistanceFromMid * 1.2)
            let score = pow(proportion, 0.72) * satWeight * lightWeight
            return RankedColor(color: color, count: bucket.count, score: score)
        }
        .sorted { $0.score > $1.score }
    }

    private static func accentScore(_ ranked: RankedColor) -> Double {
        let (_, sat, light) = ranked.color.hsl
        let midLightBonus = max(0.2, 1.0 - abs(light - 0.52) * 1.4)
        return (0.2 + sat * 2.0) * midLightBonus * (0.6 + ranked.score)
    }
}
