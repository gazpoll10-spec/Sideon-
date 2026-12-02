import Foundation

public struct DetectedBall: Sendable, Equatable {
    public var center: Vec2
    public var radius: Double
    public var score: Double

    public init(center: Vec2, radius: Double, score: Double) {
        self.center = center
        self.radius = radius
        self.score = score
    }
}

struct ImageBlob {
    var sumX: Double = 0
    var sumY: Double = 0
    var area: Int = 0
    var minX: Int = 0
    var minY: Int = 0
    var maxX: Int = 0
    var maxY: Int = 0
    var perimeter: Int = 0

    var centroid: Vec2 {
        guard area > 0 else { return .zero }
        return Vec2(sumX / Double(area), sumY / Double(area))
    }

    var equivalentRadius: Double {
        (Double(area) / Double.pi).squareRoot()
    }

    var aspect: Double {
        let w = max(1, maxX - minX + 1)
        let h = max(1, maxY - minY + 1)
        return Double(max(w, h)) / Double(min(w, h))
    }

    var circularity: Double {
        guard perimeter > 0 else { return 0 }
        return 4 * Double.pi * Double(area) / Double(perimeter * perimeter)
    }

    func touchesBorder(width: Int, height: Int) -> Bool {
        minX <= 1 || minY <= 1 || maxX >= width - 2 || maxY >= height - 2
    }
}

public enum BallDetector {
    /// Finds the round bright object most likely to be the ball.
    /// Pass `seed` (a tap, in pixels of this image) to prefer the blob nearest that point.
    public static func findBall(in image: GrayImage, seed: Vec2? = nil) -> DetectedBall? {
        let threshold = otsuThreshold(image)
        let mask = brightMask(image, threshold: threshold)
        let blobs = connectedComponents(mask: mask, width: image.width, height: image.height, minArea: 12)
        return bestBall(blobs: blobs, image: image, expectedRadius: nil, seed: seed, requireInterior: true)
    }

    static func otsuThreshold(_ image: GrayImage) -> UInt8 {
        var histogram = [Int](repeating: 0, count: 256)
        for pixel in image.pixels {
            histogram[Int(pixel)] += 1
        }
        let total = image.pixels.count
        guard total > 0 else { return 128 }
        var sumAll = 0
        for value in 0..<256 {
            sumAll += value * histogram[value]
        }
        var sumBackground = 0
        var weightBackground = 0
        var bestVariance = -1.0
        var best = 128
        for value in 0..<256 {
            weightBackground += histogram[value]
            if weightBackground == 0 { continue }
            let weightForeground = total - weightBackground
            if weightForeground == 0 { break }
            sumBackground += value * histogram[value]
            let meanBackground = Double(sumBackground) / Double(weightBackground)
            let meanForeground = Double(sumAll - sumBackground) / Double(weightForeground)
            let variance = Double(weightBackground) * Double(weightForeground)
                * (meanBackground - meanForeground) * (meanBackground - meanForeground)
            if variance > bestVariance {
                bestVariance = variance
                best = value
            }
        }
        return UInt8(best)
    }

    static func brightMask(_ image: GrayImage, threshold: UInt8) -> [Bool] {
        var mask = [Bool](repeating: false, count: image.pixels.count)
        for index in image.pixels.indices where image.pixels[index] > threshold {
            mask[index] = true
        }
        return mask
    }

    /// Pixels that got brighter than the background by at least `threshold`.
    /// A static tripod shot leaves the ball's new position bright and the old one dark.
    static func brightDifferenceMask(current: GrayImage, background: GrayImage, threshold: Int) -> [Bool]? {
        guard current.width == background.width,
              current.height == background.height,
              current.pixels.count == background.pixels.count else { return nil }
        var mask = [Bool](repeating: false, count: current.pixels.count)
        for index in current.pixels.indices {
            let delta = Int(current.pixels[index]) - Int(background.pixels[index])
            if delta >= threshold {
                mask[index] = true
            }
        }
        return mask
    }

    static func connectedComponents(mask: [Bool], width: Int, height: Int, minArea: Int) -> [ImageBlob] {
        guard width > 0, height > 0, mask.count == width * height else { return [] }
        var visited = [Bool](repeating: false, count: mask.count)
        var blobs: [ImageBlob] = []
        var stack: [Int] = []
        stack.reserveCapacity(256)

        for start in mask.indices where mask[start] && !visited[start] {
            visited[start] = true
            stack.append(start)
            var blob = ImageBlob()
            let startX = start % width
            let startY = start / width
            blob.minX = startX
            blob.maxX = startX
            blob.minY = startY
            blob.maxY = startY

            while let index = stack.popLast() {
                let x = index % width
                let y = index / width
                blob.area += 1
                blob.sumX += Double(x) + 0.5
                blob.sumY += Double(y) + 0.5
                if x < blob.minX { blob.minX = x }
                if x > blob.maxX { blob.maxX = x }
                if y < blob.minY { blob.minY = y }
                if y > blob.maxY { blob.maxY = y }

                let neighbors = [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]
                for (nx, ny) in neighbors {
                    if nx < 0 || ny < 0 || nx >= width || ny >= height || !mask[ny * width + nx] {
                        blob.perimeter += 1
                    } else {
                        let next = ny * width + nx
                        if !visited[next] {
                            visited[next] = true
                            stack.append(next)
                        }
                    }
                }
            }

            if blob.area >= minArea {
                blobs.append(blob)
            }
        }
        return blobs
    }

    static func bestBall(
        blobs: [ImageBlob],
        image: GrayImage,
        expectedRadius: Double?,
        seed: Vec2?,
        requireInterior: Bool
    ) -> DetectedBall? {
        var best: DetectedBall?
        var bestDistance = Double.greatestFiniteMagnitude
        for blob in blobs {
            if requireInterior && blob.touchesBorder(width: image.width, height: image.height) {
                continue
            }
            let score = ballScore(blob, expectedRadius: expectedRadius)
            if score <= 0 { continue }
            let center = blob.centroid
            if let seed {
                let distance = (center - seed).length
                let limit = max(48, (expectedRadius ?? blob.equivalentRadius) * 4)
                if distance > limit { continue }
                if best == nil || distance < bestDistance {
                    bestDistance = distance
                    best = DetectedBall(center: center, radius: blob.equivalentRadius, score: score)
                }
            } else if best == nil || score > best!.score {
                best = DetectedBall(center: center, radius: blob.equivalentRadius, score: score)
            }
        }
        guard var chosen = best else { return nil }
        let refined = refineRadius(image: image, center: chosen.center, guess: chosen.radius)
        chosen = DetectedBall(center: chosen.center, radius: refined, score: chosen.score)
        return chosen
    }

    static func ballScore(_ blob: ImageBlob, expectedRadius: Double?) -> Double {
        if blob.aspect > 2.4 { return 0 }
        let radius = blob.equivalentRadius
        if radius < 2 { return 0 }
        var score = blob.circularity / blob.aspect
        if let expected = expectedRadius, expected > 0 {
            let ratio = radius / expected
            if ratio < 0.45 || ratio > 2.1 { return 0 }
            let mismatch = ratio - 1
            score *= exp(-(mismatch * mismatch) / 0.08)
        }
        return score
    }

    /// Median radius at which brightness falls off along rays from `center`.
    static func refineRadius(image: GrayImage, center: Vec2, guess: Double) -> Double {
        guard guess >= 2 else { return guess }
        let rayCount = 24
        var radii: [Double] = []
        radii.reserveCapacity(rayCount)
        for ray in 0..<rayCount {
            let angle = Double(ray) / Double(rayCount) * 2 * Double.pi
            let dx = cos(angle)
            let dy = sin(angle)
            var bestRadius = guess
            var bestGradient = 0.0
            var radius = max(1.0, guess * 0.4)
            let limit = guess * 2.3
            while radius < limit {
                let inner = sample(image, center.x + dx * radius, center.y + dy * radius)
                let outer = sample(image, center.x + dx * (radius + 1.3), center.y + dy * (radius + 1.3))
                let gradient = inner - outer
                if gradient > bestGradient {
                    bestGradient = gradient
                    bestRadius = radius + 0.65
                }
                radius += 0.65
            }
            if bestGradient > 18 {
                radii.append(bestRadius)
            }
        }
        guard radii.count >= 8 else { return guess }
        radii.sort()
        return radii[radii.count / 2]
    }

    static func sample(_ image: GrayImage, _ x: Double, _ y: Double) -> Double {
        let ix = Int(x.rounded())
        let iy = Int(y.rounded())
        return Double(image.pixel(ix, iy))
    }
}
