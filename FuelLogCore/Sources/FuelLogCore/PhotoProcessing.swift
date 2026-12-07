import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Image helpers built on ImageIO, so they work the same on iPhone, iPad and Mac.
public enum PhotoProcessing {
    /// Re-encodes any image (HEIC, PNG, JPEG…) as an upright JPEG whose long side is at most `maxPixel`.
    /// Keeps iCloud Drive usage small: a phone photo comes out around 300–600 KB.
    public static func jpeg(from data: Data, maxPixel: Int = 2048, quality: Double = 0.82) -> Data? {
        guard let image = thumbnail(data, maxPixel: maxPixel) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// Decodes an image scaled down to `maxPixel` on its long side, rotated upright.
    public static func thumbnail(_ data: Data, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary)
    }
}
