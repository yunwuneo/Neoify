import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum WidgetArtworkDownsampler {
    /// Downsamples arbitrary image bytes into a compact, WidgetKit-safe JPEG thumbnail.
    /// Keeps payload well below macOS/iOS WidgetArchiver pixel & IPC size limits.
    public static func makeWidgetThumbnailData(
        from rawData: Data,
        maxPixelSize: Int = 300,
        compressionQuality: Double = 0.82
    ) -> Data? {
        guard !rawData.isEmpty else { return nil }
        let sourceOptions: [CFString: Any] = [
            kCGImageSourceShouldCache: false
        ]
        guard let source = CGImageSourceCreateWithData(rawData as CFData, sourceOptions as CFDictionary) else {
            return nil
        }

        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize)
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            return nil
        }

        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData as CFMutableData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        let destinationOptions: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: compressionQuality
        ]
        CGImageDestinationAddImage(destination, cgImage, destinationOptions as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        let encoded = mutableData as Data
        return encoded.isEmpty ? nil : encoded
    }
}
