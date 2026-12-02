import Foundation

/// 8-bit grayscale image, row-major, used by the detector. No Apple image types.
public struct GrayImage: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public var pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(pixels.count == width * height, "GrayImage pixel count must be width * height")
        self.width = width
        self.height = height
        self.pixels = pixels
    }

    public init(width: Int, height: Int, fill: UInt8 = 0) {
        self.width = width
        self.height = height
        self.pixels = [UInt8](repeating: fill, count: width * height)
    }

    public func pixel(_ x: Int, _ y: Int) -> UInt8 {
        guard x >= 0, y >= 0, x < width, y < height else { return 0 }
        return pixels[y * width + x]
    }

    public mutating func setPixel(_ x: Int, _ y: Int, _ value: UInt8) {
        guard x >= 0, y >= 0, x < width, y < height else { return }
        pixels[y * width + x] = value
    }

    /// Filled disc. Pixel centres are used so the centroid of the raster sits on `center`.
    public static func filledCircle(
        width: Int,
        height: Int,
        center: Vec2,
        radius: Double,
        value: UInt8 = 255,
        background: UInt8 = 0
    ) -> GrayImage {
        var image = GrayImage(width: width, height: height, fill: background)
        image.fillCircle(center: center, radius: radius, value: value)
        return image
    }

    public mutating func fillCircle(center: Vec2, radius: Double, value: UInt8) {
        let r2 = radius * radius
        let minX = max(0, Int(center.x - radius) - 1)
        let maxX = min(width - 1, Int(center.x + radius) + 1)
        let minY = max(0, Int(center.y - radius) - 1)
        let maxY = min(height - 1, Int(center.y + radius) + 1)
        guard minX <= maxX, minY <= maxY else { return }
        for y in minY...maxY {
            for x in minX...maxX {
                let dx = (Double(x) + 0.5) - center.x
                let dy = (Double(y) + 0.5) - center.y
                if dx * dx + dy * dy <= r2 {
                    pixels[y * width + x] = value
                }
            }
        }
    }

    public mutating func fillRect(minX: Int, minY: Int, maxX: Int, maxY: Int, value: UInt8) {
        let x0 = max(0, minX)
        let y0 = max(0, minY)
        let x1 = min(width - 1, maxX)
        let y1 = min(height - 1, maxY)
        guard x0 <= x1, y0 <= y1 else { return }
        for y in y0...y1 {
            for x in x0...x1 {
                pixels[y * width + x] = value
            }
        }
    }

    /// Box-filter downsample. The factor is chosen so the longer side is at most `maxDimension`.
    public func downscaled(maxDimension: Int) -> GrayImage {
        guard maxDimension > 0, width > 0, height > 0 else { return self }
        let longest = max(width, height)
        if longest <= maxDimension { return self }
        let factor = Int((Double(longest) / Double(maxDimension)).rounded(.up))
        guard factor > 1 else { return self }
        let newWidth = width / factor
        let newHeight = height / factor
        guard newWidth > 0, newHeight > 0 else { return self }
        var output = [UInt8](repeating: 0, count: newWidth * newHeight)
        let area = factor * factor
        for y in 0..<newHeight {
            for x in 0..<newWidth {
                var sum = 0
                let y0 = y * factor
                let x0 = x * factor
                for dy in 0..<factor {
                    let row = (y0 + dy) * width
                    for dx in 0..<factor {
                        sum += Int(pixels[row + x0 + dx])
                    }
                }
                output[y * newWidth + x] = UInt8(sum / area)
            }
        }
        return GrayImage(width: newWidth, height: newHeight, pixels: output)
    }

    /// `clockwiseQuarters` of 1 is a 90° clockwise turn. Used when a video track is stored sideways.
    public func rotated(clockwiseQuarters: Int) -> GrayImage {
        let turns = ((clockwiseQuarters % 4) + 4) % 4
        if turns == 0 { return self }
        let newWidth = turns % 2 == 0 ? width : height
        let newHeight = turns % 2 == 0 ? height : width
        var output = [UInt8](repeating: 0, count: newWidth * newHeight)
        for y in 0..<height {
            for x in 0..<width {
                let nx: Int
                let ny: Int
                switch turns {
                case 1:
                    nx = height - 1 - y
                    ny = x
                case 2:
                    nx = width - 1 - x
                    ny = height - 1 - y
                default:
                    nx = y
                    ny = width - 1 - x
                }
                output[ny * newWidth + nx] = pixels[y * width + x]
            }
        }
        return GrayImage(width: newWidth, height: newHeight, pixels: output)
    }
}
