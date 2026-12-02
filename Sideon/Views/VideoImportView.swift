import CoreTransferable
import GolfLaunchCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct VideoImportView: View {
    let draft: SessionDraft
    var onSaved: (MeasuredShot, Double, ShotLog?, SavedClip?) -> Void

    @State private var pickerItem: PhotosPickerItem?
    @State private var phase: Phase = .picking
    @State private var summary: VideoSummary?
    @State private var videoURL: URL?
    @State private var startTime = 0.0
    @State private var frames: [GrayImage] = []
    @State private var presentation: [Double] = []
    @State private var frameIndex = 0
    @State private var timing: TimingMode = .fps240
    @State private var direction: FlightDirection
    @State private var ball: DetectedBall?
    @State private var useManual = false
    @State private var manualDiameter = 24.0
    @State private var useReference = false
    @State private var referenceMetres = 0.5
    @State private var handleA: CGPoint?
    @State private var handleB: CGPoint?
    @State private var placingHandle = 0
    @State private var message: String?
    @State private var failure: String?
    @State private var processing = false
    @State private var keepClip = true

    init(draft: SessionDraft, onSaved: @escaping (MeasuredShot, Double, ShotLog?, SavedClip?) -> Void) {
        self.draft = draft
        self.onSaved = onSaved
        _direction = State(initialValue: draft.flightDirection)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Analyse a video")
                    .font(Theme.display(32))
                    .foregroundStyle(Theme.ink)
                Text("Use a slow-motion clip filmed side-on, the same way you would place the phone. Scrub to a frame where the ball is still, tap it, then analyse.")
                    .font(.body)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                PhotosPicker(selection: $pickerItem, matching: .videos) {
                    Text(videoURL == nil ? "Choose a video" : "Choose a different video")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .foregroundStyle(Theme.ink)
                }
                .buttonStyle(.plain)

                if case .loading = phase {
                    HStack(spacing: 10) {
                        ProgressView().tint(Theme.lime)
                        Text("Reading frames")
                            .foregroundStyle(Theme.muted)
                    }
                }

                if let summary {
                    Text(String(format: "File reports %.0f fps · %.2f s", summary.nominalFrameRate, summary.duration))
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                    if summary.nominalFrameRate < 100 {
                        HonestyNote(text: "Slow-motion videos often report a playback rate around 30 fps even when they were filmed at 120 or 240. If the ball speed comes out far too low, switch the timing to 240 or 120.")
                    }
                    AdjustRow(
                        title: "Start",
                        value: String(format: "%.2f s", startTime),
                        decrement: { startTime = max(0, startTime - 0.05) },
                        increment: { startTime = min(max(0, summary.duration - 0.2), startTime + 0.05) }
                    )
                    SecondaryButton(title: "Load frames from here") {
                        loadFrames()
                    }
                }

                if !frames.isEmpty {
                    frameViewer
                    Slider(
                        value: Binding(
                            get: { Double(frameIndex) },
                            set: { frameIndex = Int($0.rounded()) }
                        ),
                        in: 0...Double(max(frames.count - 1, 0)),
                        step: 1
                    )
                    .tint(Theme.lime)
                    Text("Frame \(frameIndex + 1) of \(frames.count). This frame is treated as the ball at rest.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)

                    Picker("Timing", selection: $timing) {
                        ForEach(TimingMode.allCases) { mode in
                            Text(mode.label).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Direction", selection: $direction) {
                        ForEach(FlightDirection.allCases, id: \.self) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    Toggle("Mark the diameter yourself", isOn: $useManual)
                        .font(.footnote)
                        .tint(Theme.lime)
                    if useManual {
                        HStack {
                            Text("Diameter")
                            Slider(value: $manualDiameter, in: 8...80, step: 1)
                            Text("\(Int(manualDiameter)) px").frame(width: 52)
                        }
                        .font(.caption)
                    }
                    DisclosureGroup("Known length instead of the ball", isExpanded: $useReference) {
                        Text("Tap one end of a mark in the ball's plane, then the other.")
                            .font(.caption)
                            .foregroundStyle(Theme.muted)
                        AdjustRow(
                            title: "Length",
                            value: String(format: "%.2f m", referenceMetres),
                            decrement: { referenceMetres = max(0.1, referenceMetres - 0.05) },
                            increment: { referenceMetres = min(3, referenceMetres + 0.05) }
                        )
                    }
                    .font(.footnote)
                    .tint(Theme.lime)

                    if let scale = millimetresPerPixel {
                        Text(String(format: "%.2f mm per pixel", scale))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.lime)
                    }
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(Theme.muted)
                    }
                    if let failure {
                        Text(failure).font(.footnote).foregroundStyle(Theme.amber)
                    }
                    if !draft.cameraPlacement.isTrackingSetup {
                        Text("This clip is face-on. Good for the clubface. The tracking numbers may be less accurate than side-on.")
                            .font(.caption)
                            .foregroundStyle(Theme.amber)
                    }
                    Toggle("Keep an impact replay", isOn: $keepClip)
                        .font(.footnote)
                        .tint(Theme.lime)
                    PrimaryButton(title: processing ? "Tracking…" : "Analyse from this frame", systemImage: "scope") {
                        analyse()
                    }
                    .disabled(processing)
                }
            }
            .padding(20)
        }
        .background(Theme.background)
        .navigationTitle("Video")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await loadSummary(item) }
        }
    }

    private var frameViewer: some View {
        GeometryReader { geo in
            let image = frames[min(frameIndex, frames.count - 1)]
            ZStack {
                if let uiImage = FrameExtractor.uiImage(from: image) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geo.size.width, height: geo.size.height)
                }
                marks(image: image, in: geo.size)
                    .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onEnded { value in
                    handleTap(value.location, viewSize: geo.size, image: image)
                }
            )
        }
        .frame(height: 280)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func marks(image: GrayImage, in size: CGSize) -> some View {
        let imageSize = CGSize(width: CGFloat(image.width), height: CGFloat(image.height))
        return ZStack {
            if let ball, let point = ImageGeometry.imagePointToView(
                CGPoint(x: CGFloat(ball.center.x), y: CGFloat(ball.center.y)),
                viewSize: size,
                imageSize: imageSize,
                fill: false
            ) {
                Circle()
                    .stroke(Theme.lime, lineWidth: 2)
                    .frame(width: 28, height: 28)
                    .position(point)
            }
            if let handleA, let point = ImageGeometry.imagePointToView(handleA, viewSize: size, imageSize: imageSize, fill: false) {
                Circle().fill(Theme.amber).frame(width: 12, height: 12).position(point)
            }
            if let handleB, let point = ImageGeometry.imagePointToView(handleB, viewSize: size, imageSize: imageSize, fill: false) {
                Circle().fill(Theme.amber).frame(width: 12, height: 12).position(point)
            }
        }
    }

    private var millimetresPerPixel: Double? {
        makeCalibration().map { $0.metresPerPixel * 1000 }
    }

    private func loadSummary(_ item: PhotosPickerItem) async {
        phase = .loading
        failure = nil
        do {
            guard let movie = try await item.loadTransferable(type: VideoFile.self) else {
                phase = .picking
                failure = "That item didn't come through as a video."
                return
            }
            videoURL = movie.url
            let info = try await VideoImporter.summarize(movie.url)
            summary = info
            startTime = 0
            frames = []
            timing = info.nominalFrameRate >= 100 ? .file : .fps240
            phase = .ready
        } catch {
            phase = .picking
            failure = error.localizedDescription
        }
    }

    private func loadFrames() {
        guard let videoURL, let summary else { return }
        phase = .loading
        let quarters = summary.clockwiseQuarters
        let start = startTime
        Task {
            do {
                let clip = try await VideoImporter.readFrames(
                    url: videoURL,
                    start: start,
                    window: 0.55,
                    clockwiseQuarters: quarters,
                    maxFrames: 150
                )
                frames = clip.frames
                presentation = clip.times
                frameIndex = 0
                ball = nil
                phase = .ready
                message = "Tap the ball on a frame before it moves."
            } catch {
                phase = .ready
                failure = error.localizedDescription
            }
        }
    }

    private func handleTap(_ point: CGPoint, viewSize: CGSize, image: GrayImage) {
        let imageSize = CGSize(width: CGFloat(image.width), height: CGFloat(image.height))
        guard let pixel = ImageGeometry.viewPointToImage(point, viewSize: viewSize, imageSize: imageSize, fill: false) else {
            return
        }
        if useReference && placingHandle < 2 {
            if placingHandle == 0 {
                handleA = pixel
                placingHandle = 1
                message = "Tap the other end of the reference."
            } else {
                handleB = pixel
                placingHandle = 2
                message = "Reference set. Tap the ball too."
            }
            return
        }
        let seed = Vec2(Double(pixel.x), Double(pixel.y))
        if let found = BallDetector.findBall(in: image, seed: seed) {
            ball = found
            message = nil
            failure = nil
        } else if useManual {
            ball = DetectedBall(center: seed, radius: manualDiameter / 2, score: 0)
            message = "Using your diameter. Automatic detection didn't see a circle."
        } else {
            message = "No round ball there. Tap its middle, or mark the diameter yourself."
        }
    }

    private func makeCalibration() -> Calibration? {
        if useReference, let handleA, let handleB {
            let length = hypot(Double(handleB.x - handleA.x), Double(handleB.y - handleA.y))
            return Calibration.fromReferenceLength(
                pixelLength: length,
                metres: referenceMetres,
                cameraDistanceMetres: draft.cameraDistanceMetres,
                flightDirection: direction,
                cameraSide: draft.cameraSide
            )
        }
        let diameter = useManual ? manualDiameter : (ball?.radius ?? 0) * 2
        return Calibration.fromBallDiameter(
            diameterPixels: diameter,
            cameraDistanceMetres: draft.cameraDistanceMetres,
            flightDirection: direction,
            cameraSide: draft.cameraSide
        )
    }

    private func analyse() {
        guard frameIndex < frames.count else { return }
        let sliceFrames = Array(frames[frameIndex...])
        let sliceTimes = Array(presentation.dropFirst(frameIndex))
        guard let calibration = makeCalibration() else {
            failure = "Tap the ball first, so Sideon has a scale."
            return
        }
        guard sliceFrames.count >= 4 else {
            failure = "Need a few frames after the rest frame. Move the start time earlier."
            return
        }
        let timeline = timing.timeline(count: sliceFrames.count, presentation: sliceTimes)
        let seed = ball.map { $0.center }
        let forced: DetectedBall? = useManual ? ball : nil
        let options = TrackerOptions(
            flightDirection: direction,
            seed: seed,
            forcedBall: forced
        )
        processing = true
        failure = nil
        let club = draft.club
        let environment = draft.environment
        let sourceURL = keepClip ? videoURL : nil
        let rate = timeline.fps
        let times = timeline.times
        Task.detached {
            let tracked = BallTracker.track(frames: sliceFrames, times: times, options: options)
            let outcome: Result<MeasuredShot, AnalysisError>
            var savedLog: ShotLog?
            var impactTime = 0.0
            switch tracked {
            case .failure(let error):
                outcome = .failure(error)
            case .success(let track):
                outcome = ShotAnalyzer.analyze(
                    track: track,
                    calibration: calibration,
                    club: club,
                    environment: environment,
                    frameRate: rate
                )
                impactTime = track.flight.first?.time ?? track.restTime
                if case .success(let shot) = outcome {
                    savedLog = ShotLog.from(track: track, calibration: calibration, framesPerSecond: rate, shot: shot)
                }
            }
            let savedClip: SavedClip?
            if let sourceURL, case .success = outcome {
                let id = UUID()
                if let name = await ClipLibrary.importReplay(from: sourceURL, impact: impactTime, id: id) {
                    let index = Int((max(rate, 1) * 0.5).rounded())
                    let impactInFile = impactTime > 0.5 ? 0.5 : max(0, impactTime)
                    savedClip = SavedClip(
                        url: ClipLibrary.url(for: name),
                        impactIndex: index,
                        frameCount: max(1, Int(rate.rounded())),
                        impactTime: impactInFile
                    )
                } else {
                    savedClip = nil
                }
            } else {
                savedClip = nil
            }
            await MainActor.run {
                processing = false
                switch outcome {
                case .success(let shot):
                    onSaved(shot, rate, savedLog, savedClip)
                case .failure(let error):
                    failure = AnalysisMessages.text(for: error)
                }
            }
        }
    }

    private enum Phase {
        case picking
        case loading
        case ready
    }
}

struct VideoFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { video in
            SentTransferredFile(video.url)
        } importing: { received in
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("mov")
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.copyItem(at: received.file, to: destination)
            return VideoFile(url: destination)
        }
    }
}
