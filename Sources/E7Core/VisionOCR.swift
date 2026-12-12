import CoreGraphics
import Foundation
import Vision

public enum VisionOCRError: Error, LocalizedError {
    case requestFailed(String)

    public var errorDescription: String? {
        switch self {
        case .requestFailed(let message):
            return "Vision OCR failed: \(message)"
        }
    }
}

/// Wraps Apple Vision text recognition and lightweight RGB pixel sampling on captured frames.
public enum VisionOCR {
    private static let validItemLevels: Set<Int> = [55, 67, 70, 71, 75, 78, 80, 85, 88, 90]

    /// Recognizes English text in `cgImage` and returns top-left normalized `OCRToken`s.
    public static func recognizeText(in cgImage: CGImage, accurate: Bool = true) throws -> [OCRToken] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = accurate ? .accurate : .fast
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["en-US"]
        request.minimumTextHeight = 0.012

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            throw VisionOCRError.requestFailed(error.localizedDescription)
        }

        let observations = request.results ?? []
        return observations.compactMap { observation in
            guard let topCandidate = observation.topCandidates(1).first else { return nil }
            let bb = observation.boundingBox
            // Vision bounding boxes use bottom-left origin; convert to top-left normalized coordinates.
            let topLeftRect = NormalizedRect(
                x: Double(bb.minX),
                y: Double(1.0 - bb.maxY),
                width: Double(bb.width),
                height: Double(bb.height)
            )
            return OCRToken(
                text: topCandidate.string,
                rect: topLeftRect,
                confidence: topCandidate.confidence
            )
        }
    }

    /// Upscales a small equipment icon crop (2x) and OCRs the top-left item level (`85`/`88`/`90`)
    /// and top-right enhance badge (`+3`..`+15`).
    public static func recognizeIconBadges(
        in cgImage: CGImage,
        rect: NormalizedRect
    ) -> (itemLevel: Int?, enhanceLevel: Int?) {
        let imgW = Double(cgImage.width)
        let imgH = Double(cgImage.height)
        guard imgW > 1, imgH > 1 else { return (nil, nil) }

        let pixelRect = CGRect(
            x: floor(max(0.0, rect.minX) * imgW),
            y: floor(max(0.0, rect.minY) * imgH),
            width: max(4, ceil(min(1.0, rect.width) * imgW)),
            height: max(4, ceil(min(1.0, rect.height) * imgH))
        )
        guard let cropped = cgImage.cropping(to: pixelRect) else { return (nil, nil) }

        let upW = cropped.width * 2
        let upH = cropped.height * 2
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: upW,
            height: upH,
            bitsPerComponent: 8,
            bytesPerRow: upW * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return (nil, nil)
        }
        ctx.interpolationQuality = .high
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: upW, height: upH))
        guard let upscaled = ctx.makeImage() else { return (nil, nil) }

        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = false
        req.recognitionLanguages = ["en-US"]
        guard (try? VNImageRequestHandler(cgImage: upscaled, options: [:]).perform([req])) != nil else {
            return (nil, nil)
        }

        var itemLevel: Int?
        var enhanceLevel: Int?

        for obs in req.results ?? [] {
            guard let text = obs.topCandidates(1).first?.string else { continue }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

            // Match `+15`, `+3`, etc.
            if enhanceLevel == nil,
               let plusRange = trimmed.range(of: #"\+(\d{1,2})"#, options: .regularExpression)
            {
                let digits = trimmed[plusRange].dropFirst()
                if let val = Int(digits), (1...15).contains(val) {
                    enhanceLevel = val
                    continue
                }
            }

            // Match standalone item level (`85`, `88`, `90`, `70`, etc.)
            if itemLevel == nil {
                let digits = trimmed.replacingOccurrences(of: #"[^0-9]"#, with: "", options: .regularExpression)
                if let val = Int(digits), validItemLevels.contains(val) {
                    itemLevel = val
                }
            }
        }

        return (itemLevel, enhanceLevel)
    }

    /// Samples pixels inside the padlock icon rect to detect whether an item is locked.
    /// Calibrated against Epic Seven UI: unlocked padlock has <1% bright pixels, locked has ~35-40%.
    public static func detectPadlockLocked(in cgImage: CGImage, rect: NormalizedRect) -> Bool {
        guard let rgba = sampleRGBA(in: cgImage, rect: rect) else { return false }
        var total = 0
        var bright = 0

        for idx in stride(from: 0, to: rgba.count, by: 4) {
            let r = Int(rgba[idx])
            let g = Int(rgba[idx + 1])
            let b = Int(rgba[idx + 2])
            let a = Int(rgba[idx + 3])
            guard a > 128 else { continue }
            total += 1
            if (r + g + b) / 3 > 140 {
                bright += 1
            }
        }

        guard total > 0 else { return false }
        return Double(bright) / Double(total) >= 0.16
    }

    /// Inspects bright foreground pixels around a Manage Equipment stat delta (`▲ 25` vs `▼ 787`)
    /// to determine whether the delta is positive (orange/amber, `+1`) or negative (cyan/blue, `-1`).
    public static func detectDeltaSign(in cgImage: CGImage, rect: NormalizedRect) -> Int? {
        let expanded = NormalizedRect(
            x: max(0.0, rect.minX - 0.016),
            y: max(0.0, rect.minY - 0.006),
            width: min(1.0 - max(0.0, rect.minX - 0.016), rect.width + 0.022),
            height: min(1.0 - max(0.0, rect.minY - 0.006), rect.height + 0.012)
        )
        guard let rgba = sampleRGBA(in: cgImage, rect: expanded) else { return nil }

        var orangeCount = 0
        var blueCount = 0

        for idx in stride(from: 0, to: rgba.count, by: 4) {
            let r = Int(rgba[idx])
            let g = Int(rgba[idx + 1])
            let b = Int(rgba[idx + 2])
            let a = Int(rgba[idx + 3])
            guard a > 128 else { continue }

            // Only evaluate bright foreground glyph/arrow pixels so dark navy background never skews counts.
            guard max(r, max(g, b)) > 105 else { continue }

            if r > b + 35 {
                orangeCount += 1
            } else if b > r + 35 {
                blueCount += 1
            }
        }

        if orangeCount == 0 && blueCount == 0 {
            return nil
        }
        if orangeCount > blueCount {
            return 1
        }
        if blueCount > orangeCount {
            return -1
        }
        return nil
    }

    /// Samples pixels around a `"Buy"` text rect to verify the button background is active green
    /// rather than disabled/gray after purchase.
    public static func isGreenButton(in cgImage: CGImage, rect: NormalizedRect) -> Bool {
        // Expand slightly around the "Buy" text to include the surrounding green pill background.
        let padX = max(rect.width * 0.65, 0.018)
        let padY = max(rect.height * 0.35, 0.008)
        let x0 = max(0.0, rect.minX - padX)
        let y0 = max(0.0, rect.minY - padY)
        let expanded = NormalizedRect(
            x: x0,
            y: y0,
            width: min(1.0, rect.maxX + padX) - x0,
            height: min(1.0, rect.maxY + padY) - y0
        )

        guard let rgba = sampleRGBA(in: cgImage, rect: expanded) else { return false }

        var nonWhiteCount = 0
        var greenCount = 0

        for idx in stride(from: 0, to: rgba.count, by: 4) {
            let r = Int(rgba[idx])
            let g = Int(rgba[idx + 1])
            let b = Int(rgba[idx + 2])
            let a = Int(rgba[idx + 3])
            guard a > 128 else { continue }

            // Skip bright white "Buy" glyph pixels.
            if r > 195 && g > 195 && b > 195 {
                continue
            }

            nonWhiteCount += 1
            if g > r + 15 && g > b + 15 && g > 55 {
                greenCount += 1
            }
        }

        guard nonWhiteCount > 0 else { return false }
        return Double(greenCount) / Double(nonWhiteCount) >= 0.25
    }

    private static func sampleRGBA(in cgImage: CGImage, rect: NormalizedRect) -> [UInt8]? {
        let imgW = Double(cgImage.width)
        let imgH = Double(cgImage.height)
        guard imgW > 1, imgH > 1 else { return nil }

        let pixelRect = CGRect(
            x: floor(max(0.0, rect.minX) * imgW),
            y: floor(max(0.0, rect.minY) * imgH),
            width: max(2, ceil(min(1.0 - max(0.0, rect.minX), rect.width) * imgW)),
            height: max(2, ceil(min(1.0 - max(0.0, rect.minY), rect.height) * imgH))
        )

        guard let cropped = cgImage.cropping(to: pixelRect) else { return nil }
        let w = cropped.width
        let h = cropped.height
        guard w > 0, h > 0 else { return nil }

        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &rgba,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.draw(cropped, in: CGRect(x: 0, y: 0, width: w, height: h))
        return rgba
    }
}
