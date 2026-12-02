import CoreGraphics
import CoreVideo
import GolfLaunchCore
import UIKit

struct ExtractedFrame {
    var image: GrayImage
    var bufferWidth: Int
    var bufferHeight: Int
}

enum FrameExtractor {
    static func extract(from pixelBuffer: CVPixelBuffer, maxDimension: Int) -> ExtractedFrame? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
        let biplanar = format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            || format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        if biplanar {
            return downsample(
                base: CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0),
                width: CVPixelBufferGetWidthOfPlane(pixelBuffer, 0),
                height: CVPixelBufferGetHeightOfPlane(pixelBuffer, 0),
                bytesPerRow: CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0),
                bytesPerPixel: 1,
                maxDimension: maxDimension,
                luma: true
            )
        }
        if format == kCVPixelFormatType_32BGRA {
            return downsample(
                base: CVPixelBufferGetBaseAddress(pixelBuffer),
                width: CVPixelBufferGetWidth(pixelBuffer),
                height: CVPixelBufferGetHeight(pixelBuffer),
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                bytesPerPixel: 4,
                maxDimension: maxDimension,
                luma: false
            )
        }
        return nil
    }

    static func uiImage(from gray: GrayImage) -> UIImage? {
        let data = Data(gray.pixels) as CFData
        guard let provider = CGDataProvider(data: data) else { return nil }
        guard let cgImage = CGImage(
            width: gray.width,
            height: gray.height,
            bitsPerComponent: 8,
            bitsPerPixel: 8,
            bytesPerRow: gray.width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGBitmapInfo(rawValue: 0),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        ) else { return nil }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }

    /// Matches the common iPhone track transforms so the picture is upright.
    static func clockwiseQuarters(for transform: CGAffineTransform) -> Int {
        if abs(transform.a) < 0.1 && transform.b > 0.9 && transform.c < -0.9 && abs(transform.d) < 0.1 {
            return 1
        }
        if transform.a < -0.9 && abs(transform.b) < 0.1 && abs(transform.c) < 0.1 && transform.d < -0.9 {
            return 2
        }
        if abs(transform.a) < 0.1 && transform.b < -0.9 && transform.c > 0.9 && abs(transform.d) < 0.1 {
            return 3
        }
        return 0
    }

    private static func downsample(
        base: UnsafeMutableRawPointer?,
        width: Int,
        height: Int,
        bytesPerRow: Int,
        bytesPerPixel: Int,
        maxDimension: Int,
        luma: Bool
    ) -> ExtractedFrame? {
        guard let base, width > 0, height > 0, bytesPerRow > 0 else { return nil }
        let longest = max(width, height)
        let factor = max(1, Int((Double(longest) / Double(max(maxDimension, 1))).rounded(.up)))
        let newWidth = width / factor
        let newHeight = height / factor
        guard newWidth > 0, newHeight > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: newWidth * newHeight)
        let source = base.assumingMemoryBound(to: UInt8.self)
        let area = factor * factor
        for y in 0..<newHeight {
            for x in 0..<newWidth {
                var sum = 0
                for dy in 0..<factor {
                    let row = source.advanced(by: (y * factor + dy) * bytesPerRow)
                    for dx in 0..<factor {
                        let offset = (x * factor + dx) * bytesPerPixel
                        if luma {
                            sum += Int(row[offset])
                        } else {
                            let blue = Int(row[offset])
                            let green = Int(row[offset + 1])
                            let red = Int(row[offset + 2])
                            sum += (red * 54 + green * 183 + blue * 19) / 256
                        }
                    }
                }
                pixels[y * newWidth + x] = UInt8(sum / area)
            }
        }
        return ExtractedFrame(
            image: GrayImage(width: newWidth, height: newHeight, pixels: pixels),
            bufferWidth: width,
            bufferHeight: height
        )
    }
}
