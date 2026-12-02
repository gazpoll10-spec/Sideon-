import AVFoundation
import SwiftUI

struct ImpactReplayView: View {
    var shot: ShotRecord
    @State private var image: UIImage?
    @State private var index = 0
    @State private var playing = false
    @State private var drawing = false
    @State private var lineStart: CGPoint?
    @State private var lineEnd: CGPoint?
    @State private var loadedDuration = 1.0

    private var frameCount: Int { max(shot.replayFrameCount, 1) }
    private var impactIndex: Int { min(max(shot.impactFrameIndex, 0), frameCount - 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Eyebrow(text: "Impact replay")
                Spacer()
                if !shot.cameraPlacement.isTrackingSetup {
                    Text("Face-on")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.amber.opacity(0.18), in: Capsule())
                        .foregroundStyle(Theme.amber)
                }
            }
            if shot.clipFileName.isEmpty {
                Text("No clip for this shot. Turn on Keep impact clips before you film, or import a video with the replay left on.")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            } else {
                GeometryReader { geo in
                    ZStack {
                        if let image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(width: geo.size.width, height: geo.size.height)
                        } else {
                            ProgressView().tint(Theme.lime)
                        }
                        if let lineStart, let lineEnd {
                            Path { path in
                                path.move(to: lineStart)
                                path.addLine(to: lineEnd)
                            }
                            .stroke(Theme.lime, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        }
                        if index == impactIndex {
                            VStack {
                                Text("Impact")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Theme.lime, in: Capsule())
                                    .foregroundStyle(Color(red: 0.12, green: 0.14, blue: 0.05))
                                Spacer()
                            }
                            .padding(8)
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(drawing ? DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if lineStart == nil { lineStart = value.startLocation }
                            lineEnd = value.location
                        }
                        .onEnded { _ in
                            saveLine(in: geo.size)
                        } : nil)
                }
                .frame(height: 220)
                .background(Color.black, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                Slider(
                    value: Binding(
                        get: { Double(index) },
                        set: { index = Int($0.rounded()); playing = false; showFrame() }
                    ),
                    in: 0...Double(frameCount - 1),
                    step: 1
                )
                .tint(Theme.lime)
                Text(index == impactIndex ? "On the impact frame" : "Frame \(index + 1) of \(frameCount)")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)

                HStack(spacing: 8) {
                    stepButton("backward.frame") { step(-1) }
                    Button(playing ? "Pause" : "Play 1/8") {
                        playing.toggle()
                        if playing { play() }
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Theme.lime, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(Color(red: 0.12, green: 0.14, blue: 0.05))
                    stepButton("forward.frame") { step(1) }
                    Button(drawing ? "Done" : "Line") {
                        drawing.toggle()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(Theme.ink)
                }
                .buttonStyle(.plain)
                Text("Slow motion is one eighth speed. The line is only a mark on this frame, for the face angle or the target.")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
            }
        }
        .onAppear {
            index = impactIndex
            showFrame()
        }
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 44, height: 40)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(Theme.ink)
        }
    }

    private func step(_ delta: Int) {
        playing = false
        index = min(max(index + delta, 0), frameCount - 1)
        showFrame()
    }

    private func play() {
        guard playing else { return }
        let fps = max(shot.frameRate, 30)
        let delay = (1.0 / fps) / 0.125
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard playing else { return }
            if index >= frameCount - 1 {
                playing = false
                return
            }
            index += 1
            showFrame()
            play()
        }
    }

    private func showFrame() {
        let url = ClipLibrary.url(for: shot.clipFileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let wanted = index
        let count = max(shot.replayFrameCount, 2)
        Task {
            let asset = AVURLAsset(url: url)
            let seconds = CMTimeGetSeconds((try? await asset.load(.duration)) ?? .zero)
            let duration = (seconds.isFinite && seconds > 0) ? seconds : Double(count) / max(shot.frameRate, 1)
            let step = duration / Double(count - 1)
            let time = CMTime(seconds: Double(wanted) * step, preferredTimescale: 600)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.requestedTimeToleranceBefore = CMTime(seconds: step, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: step, preferredTimescale: 600)
            guard let cgImage = try? await generator.image(at: time).image else { return }
            let rendered = UIImage(cgImage: cgImage)
            await MainActor.run {
                loadedDuration = duration
                if index == wanted { image = rendered }
            }
        }
    }

    private func saveLine(in size: CGSize) {
        guard let lineStart, let lineEnd, size.width > 1, size.height > 1 else { return }
        shot.replayLine = ReplayLine(x1: lineStart.x, y1: lineStart.y, x2: lineEnd.x, y2: lineEnd.y)
    }
}
