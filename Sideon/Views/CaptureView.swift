import AVFoundation
import GolfLaunchCore
import SwiftUI
import UIKit

struct CaptureView: View {
    let draft: SessionDraft
    var onSaved: (MeasuredShot, Double, ShotLog?, SavedClip?) -> Void

    @StateObject private var camera = CameraController()
    @SwiftUI.Environment(\.verticalSizeClass) private var verticalSize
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
    @State private var processing = false
    @State private var failure: String?

    init(draft: SessionDraft, onSaved: @escaping (MeasuredShot, Double, ShotLog?, SavedClip?) -> Void) {
        self.draft = draft
        self.onSaved = onSaved
        _direction = State(initialValue: draft.flightDirection)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                CameraPreview(session: camera.session, rotationAngle: camera.rotationAngle) { viewPoint, devicePoint in
                    handleTap(viewPoint, in: geo.size, devicePoint: devicePoint)
                }
                .frame(width: geo.size.width, height: geo.size.height)

                decorations(in: geo.size)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .allowsHitTesting(false)

                if processing {
                    processingOverlay
                } else if cameraBlocked && !screenshotTour {
                    unavailable
                } else {
                    controls
                }
            }
        }
        .background(Color.black)
        .navigationTitle("Capture")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            camera.start()
            camera.updateRotation()
        }
        .onDisappear { camera.stop() }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            camera.updateRotation()
        }
    }

    private func decorations(in size: CGSize) -> some View {
        ZStack {
            if let center = watchCenter,
               let viewPoint = ImageGeometry.analysisPointToView(
                CGPoint(x: CGFloat(center.x), y: CGFloat(center.y)),
                viewSize: size,
                bufferSize: camera.bufferSize,
                analysisSize: camera.analysisSize
               ) {
                let radius = displayedRadius(in: size)
                Circle()
                    .stroke(Theme.lime, lineWidth: 2)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(viewPoint)
                directionArrow(from: viewPoint, in: size)
            }
            if useReference {
                referenceMarks(in: size)
            }
            VStack {
                HStack(spacing: 8) {
                    badge(fpsBadge)
                    badge(shutterBadge)
                    if camera.exposureLocked { badge("Locked") }
                    if camera.armed { badge("Armed") }
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.top, 8)
                Spacer()
            }
        }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let failure {
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                if !draft.cameraPlacement.isTrackingSetup {
                    Text("Face-on. The clip still records the face closing. Speed and launch from this angle may be off.")
                        .font(.caption)
                        .foregroundStyle(Theme.amber)
                }
                Text(camera.statusText)
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            if let scale = millimetresPerPixel {
                Text(String(format: "%.2f mm per pixel · ball %.0f px across", scale, ballPixels))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ballPixels < 12 ? Theme.amber : Theme.lime)
            }
            if ballPixels > 0 && ballPixels < 12 {
                Text("The ball is small in the frame, so speed will be noisy. Move closer if you can.")
                    .font(.caption)
                    .foregroundStyle(Theme.amber)
            }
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
                    Text("\(Int(manualDiameter)) px")
                        .frame(width: 48)
                }
                .font(.caption)
            }
            DisclosureGroup("Calibrate with a known length", isExpanded: $useReference) {
                Text("Put two marks on something in the same plane as the ball, such as a 50 cm alignment stick. Tap one end, then the other.")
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
            HStack(spacing: 8) {
                Button(camera.armed ? "Disarm" : "Arm") {
                    if camera.armed {
                        camera.disarm()
                    } else {
                        arm()
                    }
                }
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Theme.lime, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(Color(red: 0.12, green: 0.14, blue: 0.05))
                Button("Analyse buffer") {
                    let clip = camera.takeBuffer()
                    analyse(images: clip.images, times: clip.times)
                }
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .foregroundStyle(Theme.ink)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Theme.background.opacity(0.92), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .padding(.horizontal, verticalSize == .compact ? 12 : 10)
        .padding(.bottom, 8)
    }

    private var unavailable: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(camera.statusText)
                .font(.body)
                .foregroundStyle(Theme.ink)
            if camera.authorization == .denied || camera.authorization == .restricted {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.lime)
            }
            Text("You can still analyse a slow-motion video from the setup screen.")
                .font(.footnote)
                .foregroundStyle(Theme.muted)
        }
        .padding(16)
        .background(Theme.background.opacity(0.94), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding()
    }

    private var processingOverlay: some View {
        VStack(spacing: 12) {
            ProgressView()
                .tint(Theme.lime)
            Text("Tracking the ball")
                .font(.headline)
                .foregroundStyle(Theme.ink)
        }
        .padding(24)
        .background(Theme.background.opacity(0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.bottom, 40)
    }

    /// Screenshot runs still use this view. A simulator has no camera picture, so the
    /// calibration controls stay on the black preview instead of being replaced by the
    /// "no camera" card. The status line is still the camera controller's own text.
    private var screenshotTour: Bool {
        CommandLine.arguments.contains("-screenshotTour")
    }

    private var cameraBlocked: Bool {
        camera.authorization == .denied || camera.authorization == .restricted || camera.unsupportedCamera
    }

    private var fpsBadge: String {
        let fps = camera.measuredFPS > 1 ? camera.measuredFPS : camera.configuredFPS
        guard fps > 1 else { return "…" }
        return "\(Int(fps.rounded())) fps"
    }

    private var shutterBadge: String {
        guard camera.shutterSeconds > 0 else { return "Shutter" }
        let denom = Int((1.0 / camera.shutterSeconds).rounded())
        return "1/\(max(denom, 1)) s"
    }

    private var watchCenter: Vec2? {
        if useManual, let ball {
            return Vec2(ball.center.x, ball.center.y)
        }
        if let ball { return ball.center }
        return nil
    }

    private var ballPixels: Double {
        if useManual { return manualDiameter }
        return (ball?.radius ?? 0) * 2
    }

    private var millimetresPerPixel: Double? {
        guard let calibration = makeCalibration() else { return nil }
        return calibration.metresPerPixel * 1000
    }

    private func badge(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Theme.background.opacity(0.72), in: Capsule())
            .foregroundStyle(Theme.ink)
    }

    private func displayedRadius(in size: CGSize) -> CGFloat {
        let radius = useManual ? manualDiameter / 2 : (ball?.radius ?? 8.0)
        guard camera.analysisSize.width > 1, camera.bufferSize.width > 1 else { return 16 }
        let scale = max(size.width / camera.bufferSize.width, size.height / camera.bufferSize.height)
        let bufferRadius = CGFloat(radius) * camera.bufferSize.width / camera.analysisSize.width
        return bufferRadius * scale
    }

    private func directionArrow(from origin: CGPoint, in size: CGSize) -> some View {
        let sign: CGFloat = direction == .imageRight ? 1 : -1
        return Path { path in
            path.move(to: origin)
            path.addLine(to: CGPoint(x: origin.x + sign * 70, y: origin.y))
        }
        .stroke(Theme.amber, style: StrokeStyle(lineWidth: 2, lineCap: .round))
    }

    private func referenceMarks(in size: CGSize) -> some View {
        ZStack {
            if let handleA, let point = analysisToView(handleA, in: size) {
                Circle().fill(Theme.amber).frame(width: 14, height: 14).position(point)
            }
            if let handleB, let point = analysisToView(handleB, in: size) {
                Circle().fill(Theme.amber).frame(width: 14, height: 14).position(point)
            }
        }
    }

    private func analysisToView(_ point: CGPoint, in size: CGSize) -> CGPoint? {
        ImageGeometry.analysisPointToView(point, viewSize: size, bufferSize: camera.bufferSize, analysisSize: camera.analysisSize)
    }

    private func handleTap(_ viewPoint: CGPoint, in viewSize: CGSize, devicePoint: CGPoint) {
        camera.lockFocus(at: devicePoint)
        guard let analysis = ImageGeometry.viewPointToAnalysis(
            viewPoint,
            viewSize: viewSize,
            bufferSize: camera.bufferSize,
            analysisSize: camera.analysisSize
        ) else {
            message = "The camera picture isn't ready yet."
            return
        }
        if useReference && placingHandle < 2 {
            if placingHandle == 0 {
                handleA = analysis
                placingHandle = 1
                message = "Tap the other end of the reference."
            } else {
                handleB = analysis
                placingHandle = 2
                message = "Reference set. Tap the ball as well, so Sideon knows where to watch."
            }
            return
        }
        let seed = Vec2(Double(analysis.x), Double(analysis.y))
        if let frame = camera.latestFrame(), let found = BallDetector.findBall(in: frame, seed: seed) {
            ball = found
            message = nil
            failure = nil
        } else if useManual {
            ball = DetectedBall(center: seed, radius: manualDiameter / 2, score: 0)
            message = "Using your diameter at the tap. Automatic detection didn't see a circle."
        } else {
            ball = nil
            message = "No round ball there. Tap the middle of it, or mark the diameter yourself."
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

    private func arm() {
        guard let center = watchCenter, let calibration = makeCalibration() else {
            failure = "Tap the ball first. Sideon needs a scale before it can arm."
            return
        }
        failure = nil
        let forced: DetectedBall? = useManual
            ? DetectedBall(center: center, radius: manualDiameter / 2, score: 1)
            : nil
        camera.arm(center: center, radius: centerRadius) { images, times in
            analyse(images: images, times: times, calibration: calibration, forced: forced, seed: center)
        }
    }

    private var centerRadius: Double {
        useManual ? manualDiameter / 2 : (ball?.radius ?? 12.0)
    }

    private func analyse(images: [GrayImage], times: [Double]) {
        guard let center = watchCenter, let calibration = makeCalibration() else {
            failure = "Tap the ball first."
            return
        }
        let forced: DetectedBall? = useManual
            ? DetectedBall(center: center, radius: manualDiameter / 2, score: 1)
            : nil
        analyse(images: images, times: times, calibration: calibration, forced: forced, seed: center)
    }

    private func analyse(
        images: [GrayImage],
        times: [Double],
        calibration: Calibration,
        forced: DetectedBall?,
        seed: Vec2
    ) {
        guard images.count >= 4 else {
            failure = "Not enough frames yet. Arm, pause, then swing."
            camera.disarm()
            return
        }
        processing = true
        failure = nil
        camera.disarm()
        let fps = camera.configuredFPS > 1 ? camera.configuredFPS : 240
        let club = draft.club
        let environment = draft.environment
        let options = TrackerOptions(flightDirection: calibration.flightDirection, seed: seed, forcedBall: forced)
        Task.detached {
            let tracked = BallTracker.track(frames: images, times: times, options: options)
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
                    frameRate: fps
                )
                impactTime = track.flight.first?.time ?? track.restTime
                if case .success(let shot) = outcome {
                    savedLog = ShotLog.from(track: track, calibration: calibration, framesPerSecond: fps, shot: shot)
                }
            }
            let keep = UserDefaults.standard.object(forKey: "sideon.keepClips") as? Bool ?? true
            let rate = max(30, Int(fps.rounded()))
            var clip: SavedClip?
            if keep, case .success = outcome, let taken = camera.impactClip(around: impactTime) {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
                if (try? await ImpactClipWriter.write(frames: taken.frames, framesPerSecond: rate, to: url)) != nil {
                    clip = SavedClip(
                        url: url,
                        impactIndex: taken.impactIndex,
                        frameCount: taken.frames.count,
                        impactTime: Double(taken.impactIndex) / Double(rate)
                    )
                }
            }
            await MainActor.run {
                processing = false
                switch outcome {
                case .success(let shot):
                    onSaved(shot, fps, savedLog, clip)
                case .failure(let error):
                    failure = AnalysisMessages.text(for: error)
                }
            }
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    var rotationAngle: CGFloat
    var onTap: (CGPoint, CGPoint) -> Void

    func makeUIView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.onTap = onTap
        return view
    }

    func updateUIView(_ uiView: CameraPreviewView, context: Context) {
        uiView.previewLayer.session = session
        uiView.onTap = onTap
        if let connection = uiView.previewLayer.connection,
           connection.isVideoRotationAngleSupported(rotationAngle) {
            connection.videoRotationAngle = rotationAngle
        }
    }
}

final class CameraPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    var onTap: ((CGPoint, CGPoint) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        addGestureRecognizer(tap)
        backgroundColor = .black
    }

    required init?(coder: NSCoder) {
        fatalError("Camera preview is built in code")
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: self)
        let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: point)
        onTap?(point, devicePoint)
    }
}
