import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageEncodingError: Error, LocalizedError {
    case cropFailed
    case resizeFailed
    case encodeFailed

    public var errorDescription: String? {
        switch self {
        case .cropFailed: return "Failed to crop captured image."
        case .resizeFailed: return "Failed to resize image."
        case .encodeFailed: return "Failed to encode image as JPEG."
        }
    }
}

/// Crops and downscales a `CGImage` into a compact JPEG suitable for MCP image content blocks.
public enum ImageEncoding {
    public static func cropAndEncodeJPEG(
        cgImage: CGImage,
        crop: NormalizedRect? = nil,
        maxWidth: Int = 1280,
        quality: Double = 0.78
    ) throws -> (data: Data, width: Int, height: Int) {
        let workingImage: CGImage
        if let crop {
            let imgW = Double(cgImage.width)
            let imgH = Double(cgImage.height)
            let clampedX = max(0.0, min(1.0, crop.x))
            let clampedY = max(0.0, min(1.0, crop.y))
            let clampedMaxX = max(clampedX, min(1.0, crop.maxX))
            let clampedMaxY = max(clampedY, min(1.0, crop.maxY))
            let pixelRect = CGRect(
                x: floor(clampedX * imgW),
                y: floor(clampedY * imgH),
                width: max(2, ceil((clampedMaxX - clampedX) * imgW)),
                height: max(2, ceil((clampedMaxY - clampedY) * imgH))
            )
            guard let cropped = cgImage.cropping(to: pixelRect) else {
                throw ImageEncodingError.cropFailed
            }
            workingImage = cropped
        } else {
            workingImage = cgImage
        }

        let targetImage: CGImage
        let targetW: Int
        let targetH: Int

        if maxWidth > 0 && workingImage.width > maxWidth {
            let scale = Double(maxWidth) / Double(workingImage.width)
            targetW = maxWidth
            targetH = max(1, Int((Double(workingImage.height) * scale).rounded()))
            let colorSpace = CGColorSpaceCreateDeviceRGB()
            guard let ctx = CGContext(
                data: nil,
                width: targetW,
                height: targetH,
                bitsPerComponent: 8,
                bytesPerRow: targetW * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
                throw ImageEncodingError.resizeFailed
            }
            ctx.interpolationQuality = .high
            ctx.draw(workingImage, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            guard let resized = ctx.makeImage() else {
                throw ImageEncodingError.resizeFailed
            }
            targetImage = resized
        } else {
            targetW = workingImage.width
            targetH = workingImage.height
            targetImage = workingImage
        }

        let outData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            outData,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else {
            throw ImageEncodingError.encodeFailed
        }
        let options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: max(0.1, min(1.0, quality))
        ]
        CGImageDestinationAddImage(dest, targetImage, options as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw ImageEncodingError.encodeFailed
        }

        return (outData as Data, targetW, targetH)
    }
}
