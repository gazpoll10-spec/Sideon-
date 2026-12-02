import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import GolfLaunchCore

struct ImpactFrame {
    var time: Double
    var width: Int
    var height: Int
    var luma: [UInt8]
}

/// A short rolling store of downscaled frames. Full-rate colour buffers would
/// be hundreds of megabytes; this keeps about 1.3 seconds of luma at 480 px.
final class ImpactClipBuffer {
    private let lock = NSLock()
    private var frames: [ImpactFrame] = []
    private let maxAge = 1.3
    private let maxDimension = 480

    func append(pixelBuffer: CVPixelBuffer, time: Double) {
        guard let frame = Self.downsample(pixelBuffer, time: time, maxDimension: maxDimension) else { return }
        lock.lock()
        frames.append(frame)
        let cutoff = time - maxAge
        if let firstKeep = frames.firstIndex(where: { $0.time >= cutoff }), firstKeep > 0 {
            frames.removeFirst(firstKeep)
        }
        lock.unlock()
    }

    func clip(around impact: Double) -> (frames: [ImpactFrame], impactIndex: Int)? {
        lock.lock()
        let snapshot = frames
        lock.unlock()
        guard let slice = ImpactWindow.slice(times: snapshot.map(\.time), impact: impact) else { return nil }
        let chosen = slice.indices.map { snapshot[$0] }
        return (chosen, slice.impactIndex)
    }

    private static func downsample(_ pixelBuffer: CVPixelBuffer, time: Double, maxDimension: Int) -> ImpactFrame? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
        let biplanar = format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            || format == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let base: UnsafeMutableRawPointer?
        let width: Int
        let height: Int
        let bytesPerRow: Int
        let bytesPerPixel: Int
        if biplanar {
            base = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0)
            width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
            height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
            bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
            bytesPerPixel = 1
        } else if format == kCVPixelFormatType_32BGRA {
            base = CVPixelBufferGetBaseAddress(pixelBuffer)
            width = CVPixelBufferGetWidth(pixelBuffer)
            height = CVPixelBufferGetHeight(pixelBuffer)
            bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
            bytesPerPixel = 4
        } else {
            return nil
        }
        guard let base, width > 0, height > 0 else { return nil }
        let factor = max(1, Int((Double(max(width, height)) / Double(maxDimension)).rounded(.up)))
        let newWidth = width / factor
        let newHeight = height / factor
        guard newWidth > 2, newHeight > 2 else { return nil }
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
                        if biplanar {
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
        return ImpactFrame(time: time, width: newWidth, height: newHeight, luma: pixels)
    }
}

enum ImpactClipWriter {
    static func write(frames: [ImpactFrame], framesPerSecond: Int, to url: URL) async throws {
        guard let first = frames.first, framesPerSecond > 0 else {
            throw ClipError.empty
        }
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        let codecs: [AVVideoCodecType] = [.hevc, .h264]
        var writer: AVAssetWriter?
        var input: AVAssetWriterInput?
        var adaptor: AVAssetWriterInputPixelBufferAdaptor?
        var lastError: Error = ClipError.unwritable
        for codec in codecs {
            if FileManager.default.fileExists(atPath: url.path) {
                try? FileManager.default.removeItem(at: url)
            }
            let candidate = try AVAssetWriter(outputURL: url, fileType: .mp4)
            let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings(width: first.width, height: first.height, codec: codec))
            videoInput.expectsMediaDataInRealTime = false
            let pixelAdaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: videoInput,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: first.width,
                    kCVPixelBufferHeightKey as String: first.height
                ]
            )
            guard candidate.canAdd(videoInput) else { continue }
            candidate.add(videoInput)
            if candidate.startWriting() {
                writer = candidate
                input = videoInput
                adaptor = pixelAdaptor
                break
            }
            lastError = candidate.error ?? ClipError.unwritable
        }
        guard let writer, let input, let adaptor else { throw lastError }
        writer.startSession(atSourceTime: .zero)
        let fps = CMTimeScale(framesPerSecond)
        for (index, frame) in frames.enumerated() {
            while !input.isReadyForMoreMediaData {
                Thread.sleep(forTimeInterval: 0.002)
            }
            guard let buffer = pixelBuffer(from: frame, pool: adaptor.pixelBufferPool) else { continue }
            let time = CMTime(value: CMTimeValue(index), timescale: fps)
            if !adaptor.append(buffer, withPresentationTime: time) {
                throw writer.error ?? ClipError.unwritable
            }
        }
        input.markAsFinished()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting { continuation.resume() }
        }
        if writer.status != .completed { throw writer.error ?? ClipError.unwritable }
    }

    static func makeSampleClip(frameCount: Int = 48, framesPerSecond: Int = 240, impactIndex: Int = 24) async throws -> (url: URL, impactIndex: Int, frameCount: Int) {
        let width = 320
        let height = 180
        var frames: [ImpactFrame] = []
        for index in 0..<frameCount {
            var luma = [UInt8](repeating: 18, count: width * height)
            let ballX = 70
            let ballY = 110
            fillCircle(&luma, width: width, height: height, cx: ballX, cy: ballY, radius: 10, value: 230)
            let angle = Double(index - impactIndex) * 0.08
            let x2 = ballX + Int((70 * cos(angle)).rounded())
            let y2 = ballY - Int((50 * sin(angle)).rounded())
            drawLine(&luma, width: width, height: height, x0: ballX, y0: ballY, x1: x2, y1: y2, value: 200)
            frames.append(ImpactFrame(time: Double(index) / Double(framesPerSecond), width: width, height: height, luma: luma))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("sideon-sample-\(UUID().uuidString).mp4")
        try await write(frames: frames, framesPerSecond: framesPerSecond, to: url)
        return (url, impactIndex, frameCount)
    }

    private static func videoSettings(width: Int, height: Int, codec: AVVideoCodecType) -> [String: Any] {
        [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: max(2, width - width % 2),
            AVVideoHeightKey: max(2, height - height % 2),
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_500_000]
        ]
    }

    private static func pixelBuffer(from frame: ImpactFrame, pool: CVPixelBufferPool?) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        }
        if buffer == nil {
            CVPixelBufferCreate(
                nil,
                frame.width,
                frame.height,
                kCVPixelFormatType_32BGRA,
                nil,
                &buffer
            )
        }
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        let dest = base.assumingMemoryBound(to: UInt8.self)
        for y in 0..<frame.height {
            let row = dest.advanced(by: y * rowBytes)
            for x in 0..<frame.width {
                let value = frame.luma[y * frame.width + x]
                let offset = x * 4
                row[offset] = value
                row[offset + 1] = value
                row[offset + 2] = value
                row[offset + 3] = 255
            }
        }
        return buffer
    }

    private static func fillCircle(_ pixels: inout [UInt8], width: Int, height: Int, cx: Int, cy: Int, radius: Int, value: UInt8) {
        let r2 = radius * radius
        for y in max(0, cy - radius)...min(height - 1, cy + radius) {
            for x in max(0, cx - radius)...min(width - 1, cx + radius) {
                let dx = x - cx
                let dy = y - cy
                if dx * dx + dy * dy <= r2 {
                    pixels[y * width + x] = value
                }
            }
        }
    }

    private static func drawLine(_ pixels: inout [UInt8], width: Int, height: Int, x0: Int, y0: Int, x1: Int, y1: Int, value: UInt8) {
        let steps = max(abs(x1 - x0), abs(y1 - y0), 1)
        for step in 0...steps {
            let t = Double(step) / Double(steps)
            let x = Int((Double(x0) + Double(x1 - x0) * t).rounded())
            let y = Int((Double(y0) + Double(y1 - y0) * t).rounded())
            guard x >= 0, y >= 0, x < width, y < height else { continue }
            pixels[y * width + x] = value
        }
    }
}

enum ClipError: Error {
    case empty
    case unwritable
}

enum ClipLibrary {
    static var directory: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SideonClips", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func url(for fileName: String) -> URL {
        directory.appendingPathComponent(fileName)
    }

    static func importReplay(from source: URL, impact: Double, id: UUID) async -> String? {
        let name = "\(id.uuidString).mp4"
        let destination = url(for: name)
        let asset = AVURLAsset(url: source)
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else { return nil }
        let start = max(0, impact - 0.5)
        export.outputURL = destination
        export.outputFileType = .mp4
        export.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            duration: CMTime(seconds: 1.0, preferredTimescale: 600)
        )
        await withCheckedContinuation { continuation in
            export.exportAsynchronously { continuation.resume() }
        }
        return export.status == .completed ? name : nil
    }

    static func prune(keeping newest: Int) {
        let folder = directory
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )) ?? []
        let ranked = files.compactMap { url -> (URL, Date)? in
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return (url, date)
        }.sorted { $0.1 > $1.1 }
        for item in ranked.dropFirst(max(0, newest)) {
            try? FileManager.default.removeItem(at: item.0)
        }
    }
}
