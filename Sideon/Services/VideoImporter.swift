import AVFoundation
import CoreMedia
import Foundation
import GolfLaunchCore

struct VideoSummary {
    var duration: Double
    var nominalFrameRate: Double
    var clockwiseQuarters: Int
}

enum ImportError: LocalizedError {
    case noVideo
    case unreadable
    case noFrames

    var errorDescription: String? {
        switch self {
        case .noVideo:
            return "That file has no video track."
        case .unreadable:
            return "The video couldn't be read."
        case .noFrames:
            return "No frames came out of that part of the video. Try an earlier start time."
        }
    }
}

enum VideoImporter {
    static func summarize(_ url: URL) async throws -> VideoSummary {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ImportError.noVideo
        }
        let duration = try await asset.load(.duration)
        let nominal = try await track.load(.nominalFrameRate)
        let transform = try await track.load(.preferredTransform)
        let seconds = CMTimeGetSeconds(duration)
        return VideoSummary(
            duration: seconds.isFinite ? seconds : 0,
            nominalFrameRate: Double(nominal),
            clockwiseQuarters: FrameExtractor.clockwiseQuarters(for: transform)
        )
    }

    static func readFrames(
        url: URL,
        start: Double,
        window: Double,
        clockwiseQuarters: Int,
        maxFrames: Int
    ) async throws -> (frames: [GrayImage], times: [Double]) {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ImportError.noVideo
        }
        let quarters = clockwiseQuarters
        return try await Task.detached(priority: .userInitiated) {
            let reader = try AVAssetReader(asset: asset)
            let settings: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            ]
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
            output.alwaysCopiesSampleData = false
            let startTime = CMTime(seconds: max(0, start), preferredTimescale: 600)
            let length = CMTime(seconds: max(0.05, window), preferredTimescale: 600)
            reader.timeRange = CMTimeRange(start: startTime, duration: length)
            guard reader.canAdd(output) else { throw ImportError.unreadable }
            reader.add(output)
            guard reader.startReading() else { throw ImportError.unreadable }

            var frames: [GrayImage] = []
            var times: [Double] = []
            while frames.count < maxFrames, let sample = output.copyNextSampleBuffer() {
                guard let buffer = CMSampleBufferGetImageBuffer(sample),
                      let extracted = FrameExtractor.extract(from: buffer, maxDimension: 1280) else { continue }
                let image = quarters == 0 ? extracted.image : extracted.image.rotated(clockwiseQuarters: quarters)
                frames.append(image)
                times.append(CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample)))
            }
            if frames.isEmpty { throw ImportError.noFrames }
            return (frames, times)
        }.value
    }
}

enum TimingMode: String, CaseIterable, Identifiable {
    case file
    case fps120
    case fps240

    var id: String { rawValue }

    var label: String {
        switch self {
        case .file: return "File timestamps"
        case .fps120: return "120 fps"
        case .fps240: return "240 fps"
        }
    }

    func timeline(count: Int, presentation: [Double]) -> (times: [Double], fps: Double) {
        switch self {
        case .fps120:
            return ((0..<count).map { Double($0) / 120 }, 120)
        case .fps240:
            return ((0..<count).map { Double($0) / 240 }, 240)
        case .file:
            let base = presentation.first ?? 0
            let times = presentation.map { $0 - base }
            let span = (times.last ?? 0) - (times.first ?? 0)
            let fps = span > 1e-4 ? Double(max(count - 1, 1)) / span : 240
            return (times, fps)
        }
    }
}
