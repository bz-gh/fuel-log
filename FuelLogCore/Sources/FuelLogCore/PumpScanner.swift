import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import Vision

/// Reads a pump display or receipt from a photo, entirely on the device.
///
/// Uses Apple's built-in text recognition (the same as Live Text); nothing leaves the device.
public enum PumpScanner {
    public enum ScanError: Error, LocalizedError {
        case unreadableImage

        public var errorDescription: String? { "That picture couldn't be opened." }
    }

    /// Reads image data (JPEG, HEIC, PNG…), honouring the photo's orientation.
    public static func read(imageData: Data) async throws -> PumpReading {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw ScanError.unreadableImage }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let raw = (props?[kCGImagePropertyOrientation] as? UInt32) ?? 1
        let orientation = CGImagePropertyOrientation(rawValue: raw) ?? .up
        return try await read(image, orientation: orientation)
    }

    public static func read(_ image: CGImage, orientation: CGImagePropertyOrientation = .up) async throws -> PumpReading {
        try await scan(image, orientation: orientation).reading
    }

    /// The reading plus every line of text found, for testing and troubleshooting.
    public static func scan(_ image: CGImage, orientation: CGImagePropertyOrientation = .up) async throws
        -> (reading: PumpReading, lines: [ScannedLine]) {
        try await Task.detached(priority: .userInitiated) {
            var lines: [ScannedLine] = []
            var reading = PumpReading()
            // Several looks at the photo, cheapest first, stopping as soon as the numbers add up.
            // Pump displays use segmented digits with gaps between the bars; thickening the
            // strokes joins them up so they read like ordinary digits.
            for pass in Pass.allCases {
                guard let picture = pass.prepare(image) else { continue }
                merge(try recognize(picture, orientation: orientation, level: pass.level), into: &lines)
                reading = PumpParser.parse(sorted(lines))
                if reading.verified { break }
            }
            return (reading, sorted(lines))
        }.value
    }

    private enum Pass: CaseIterable {
        case original, small, soft, darkDigits, lightDigits, smallSoft, fast

        var level: VNRequestTextRecognitionLevel { self == .fast ? .fast : .accurate }

        func prepare(_ image: CGImage) -> CGImage? {
            switch self {
            case .original, .fast: return image
            // Shrinking closes the gaps between segments, as squinting does.
            case .small: return transform(image) { $0.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale(image, to: 640)]) }
            // Softening blends the segments into solid strokes.
            case .soft: return transform(image) { $0.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: blur(image, 0.003)]).cropped(to: $0.extent) }
            case .smallSoft: return transform(image) {
                let s = $0.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale(image, to: 900)])
                return s.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 2.5]).cropped(to: s.extent)
            }
            case .darkDigits: return thicken(image, darkOnLight: true)
            case .lightDigits: return thicken(image, darkOnLight: false)
            }
        }

        private func scale(_ image: CGImage, to longSide: Double) -> Double {
            min(1, longSide / Double(max(image.width, image.height)))
        }

        private func blur(_ image: CGImage, _ fraction: Double) -> Double {
            max(1.5, Double(max(image.width, image.height)) * fraction)
        }
    }

    private static func transform(_ image: CGImage, _ apply: (CIImage) -> CIImage) -> CGImage? {
        let out = apply(CIImage(cgImage: image))
        return context.createCGImage(out, from: out.extent)
    }

    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    /// Grey, high-contrast, with strokes grown so a segmented digit's bars touch.
    private static func thicken(_ image: CGImage, darkOnLight: Bool) -> CGImage? {
        let input = CIImage(cgImage: image)
        let radius = max(2, Double(max(image.width, image.height)) * 0.004)
        let grey = input.applyingFilter("CIColorControls", parameters: [
            kCIInputSaturationKey: 0, kCIInputContrastKey: 1.6,
        ])
        let grown = grey.applyingFilter(darkOnLight ? "CIMorphologyMinimum" : "CIMorphologyMaximum",
                                        parameters: [kCIInputRadiusKey: radius])
        return context.createCGImage(grown, from: input.extent)
    }

    private static func recognize(_ image: CGImage, orientation: CGImagePropertyOrientation,
                                  level: VNRequestTextRecognitionLevel) throws -> [ScannedLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        // Correction "fixes" numbers into words, so leave it off.
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        request.minimumTextHeight = 0.015
        try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        return (request.results ?? []).compactMap { observation in
            let candidates = observation.topCandidates(3).map(\.string)
            guard !candidates.isEmpty else { return nil }
            // Vision's boxes have their origin bottom-left; flip to top-left.
            let b = observation.boundingBox
            return ScannedLine(candidates, box: CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height))
        }
    }

    /// Adds a pass's lines; one that covers the same spot as an earlier line adds its readings to it.
    private static func merge(_ new: [ScannedLine], into lines: inout [ScannedLine]) {
        for line in new {
            if let box = line.box, let i = lines.firstIndex(where: { overlap($0.box, box) > 0.5 }) {
                for c in line.candidates where !lines[i].candidates.contains(c) { lines[i].candidates.append(c) }
            } else {
                lines.append(line)
            }
        }
    }

    /// Top to bottom, then left to right, so "label above number" reads naturally.
    private static func sorted(_ lines: [ScannedLine]) -> [ScannedLine] {
        lines.sorted {
            guard let a = $0.box, let b = $1.box else { return false }
            return abs(a.midY - b.midY) > min(a.height, b.height) * 0.5 ? a.midY < b.midY : a.minX < b.minX
        }
    }

    /// Intersection over union of two boxes.
    private static func overlap(_ a: CGRect?, _ b: CGRect) -> CGFloat {
        guard let a else { return 0 }
        let i = a.intersection(b)
        guard !i.isNull, i.width > 0, i.height > 0 else { return 0 }
        let inter = i.width * i.height
        return inter / (a.width * a.height + b.width * b.height - inter)
    }
}
