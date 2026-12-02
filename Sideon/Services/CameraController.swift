import AVFoundation
import Combine
import CoreMedia
import GolfLaunchCore
import UIKit

/// High-frame-rate capture with a short shutter. Frames are kept as grayscale
/// in the same coordinate space the detector uses.
final class CameraController: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    @Published var authorization: AVAuthorizationStatus = .notDetermined
    @Published var isRunning = false
    @Published var unsupportedCamera = false
    @Published var configuredFPS: Double = 0
    @Published var measuredFPS: Double = 0
    @Published var shutterSeconds: Double = 0
    @Published var exposureLocked = false
    @Published var statusText = "Opening the camera"
    @Published var armed = false
    @Published var bufferSize: CGSize = .zero
    @Published var analysisSize: CGSize = .zero
    @Published var rotationAngle: CGFloat = 90

    private let sessionQueue = DispatchQueue(label: "sideon.camera.session")
    private let frames = FrameRing()
    private let impactClips = ImpactClipBuffer()
    var keepImpactClips = true
    private var device: AVCaptureDevice?
    private var started = false
    private var frameCounter = 0
    private var previousTimestamp: Double?

    func start() {
        authorization = AVCaptureDevice.authorizationStatus(for: .video)
        switch authorization {
        case .authorized:
            startSessionIfNeeded()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    self?.authorization = granted ? .authorized : .denied
                    if granted {
                        self?.startSessionIfNeeded()
                    } else {
                        self?.statusText = "Camera access is off"
                    }
                }
            }
        case .denied, .restricted:
            statusText = "Camera access is off"
        @unknown default:
            statusText = "Camera access is off"
        }
    }

    func stop() {
        armed = false
        frames.disarm()
        let session = session
        sessionQueue.async {
            if session.isRunning {
                session.stopRunning()
            }
        }
        isRunning = false
    }

    func latestFrame() -> GrayImage? {
        frames.latest()
    }

    func lockFocus(at devicePoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let device = self?.device else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported {
                    device.focusPointOfInterest = devicePoint
                }
                if device.isFocusModeSupported(.autoFocus) {
                    device.focusMode = .autoFocus
                }
                device.unlockForConfiguration()
            } catch {
                return
            }
            self?.sessionQueue.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let device = self?.device else { return }
                do {
                    try device.lockForConfiguration()
                    if device.isFocusModeSupported(.locked) {
                        device.focusMode = .locked
                    }
                    device.unlockForConfiguration()
                    DispatchQueue.main.async { self?.exposureLocked = true }
                } catch {
                    return
                }
            }
        }
    }

    func arm(center: Vec2, radius: Double, handler: @escaping ([GrayImage], [Double]) -> Void) {
        frames.arm(center: center, radius: radius, handler: handler)
        armed = true
        statusText = "Armed. Swing when the ball is still."
    }

    func disarm() {
        frames.disarm()
        armed = false
        statusText = "Tap the ball, then arm."
    }

    func takeBuffer() -> (images: [GrayImage], times: [Double]) {
        frames.snapshot()
    }

    /// Frames from about half a second before the launch to half a second after.
    func impactClip(around time: Double) -> (frames: [ImpactFrame], impactIndex: Int)? {
        impactClips.clip(around: time)
    }

    func updateRotation() {
        let angle = Self.angle(for: UIDevice.current.orientation)
        rotationAngle = angle
        sessionQueue.async { [weak self] in
            self?.applyRotation(angle)
        }
    }

    private func startSessionIfNeeded() {
        guard !started else { return }
        started = true
        keepImpactClips = UserDefaults.standard.object(forKey: "sideon.keepClips") as? Bool ?? true
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        let angle = Self.angle(for: UIDevice.current.orientation)
        rotationAngle = angle
        sessionQueue.async { [weak self] in
            self?.configure(rotation: angle)
        }
    }

    private func configure(rotation: CGFloat) {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            DispatchQueue.main.async {
                self.unsupportedCamera = true
                self.statusText = "This device has no back camera. Import a slow-motion video instead."
            }
            return
        }
        self.device = device
        guard let choice = bestFormat(on: device) else {
            DispatchQueue.main.async {
                self.unsupportedCamera = true
                self.statusText = "This camera doesn't offer 120 fps. Sideon needs 120 or 240."
            }
            return
        }

        session.beginConfiguration()
        session.sessionPreset = .inputPriority
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }

        do {
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else {
                session.commitConfiguration()
                fail("The camera input couldn't be added.")
                return
            }
            session.addInput(input)
            try device.lockForConfiguration()
            device.activeFormat = choice.format
            let frameDuration = CMTime(value: 1, timescale: CMTimeScale(Int32(choice.fps)))
            device.activeVideoMinFrameDuration = frameDuration
            device.activeVideoMaxFrameDuration = frameDuration
            let shutter = lockedShutter(on: device)
            device.unlockForConfiguration()

            let output = AVCaptureVideoDataOutput()
            output.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            ]
            output.alwaysDiscardsLateVideoFrames = false
            output.setSampleBufferDelegate(self, queue: sessionQueue)
            guard session.canAddOutput(output) else {
                session.commitConfiguration()
                fail("The camera output couldn't be added.")
                return
            }
            session.addOutput(output)
            if let connection = output.connection(with: .video) {
                if connection.isVideoStabilizationSupported {
                    connection.preferredVideoStabilizationMode = .off
                }
                if connection.isVideoRotationAngleSupported(rotation) {
                    connection.videoRotationAngle = rotation
                }
            }
            session.commitConfiguration()
            session.startRunning()
            DispatchQueue.main.async {
                self.configuredFPS = choice.fps
                self.shutterSeconds = shutter
                self.exposureLocked = true
                self.isRunning = true
                self.statusText = "Tap the ball to calibrate."
            }
        } catch {
            session.commitConfiguration()
            fail("The camera couldn't be configured.")
        }
    }

    private func fail(_ text: String) {
        DispatchQueue.main.async {
            self.unsupportedCamera = true
            self.statusText = text
        }
    }

    private func applyRotation(_ angle: CGFloat) {
        guard let connection = session.outputs
            .compactMap({ $0 as? AVCaptureVideoDataOutput })
            .first?
            .connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
    }

    private func bestFormat(on device: AVCaptureDevice) -> (format: AVCaptureDevice.Format, fps: Double)? {
        var best: (AVCaptureDevice.Format, Double, Int)?
        for format in device.formats {
            let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let pixels = Int(dimensions.width) * Int(dimensions.height)
            for range in format.videoSupportedFrameRateRanges {
                let fps: Double
                if range.maxFrameRate >= 240 {
                    fps = 240
                } else if range.maxFrameRate >= 120 {
                    fps = 120
                } else {
                    continue
                }
                let score = Int(fps) * 20_000_000 + min(pixels, 1920 * 1080)
                if best == nil || score > best!.2 {
                    best = (format, fps, score)
                }
            }
        }
        return best.map { ($0.0, $0.1) }
    }

    /// 1/4000 s when the sensor allows it, otherwise the shortest available.
    private func lockedShutter(on device: AVCaptureDevice) -> Double {
        let desired = CMTime(value: 1, timescale: 4000)
        let minimum = device.activeFormat.minExposureDuration
        let maximum = device.activeFormat.maxExposureDuration
        var duration = desired
        if CMTimeCompare(duration, minimum) < 0 { duration = minimum }
        if CMTimeCompare(duration, maximum) > 0 { duration = maximum }
        let iso = min(device.activeFormat.maxISO, max(device.activeFormat.minISO, 640))
        if device.isExposureModeSupported(.custom) {
            device.setExposureModeCustom(duration: duration, iso: iso, completionHandler: nil)
        }
        if device.isWhiteBalanceModeSupported(.locked) {
            device.whiteBalanceMode = .locked
        }
        let seconds = CMTimeGetSeconds(duration)
        return seconds.isFinite ? seconds : 0
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let extracted = FrameExtractor.extract(from: pixelBuffer, maxDimension: 960) else { return }
        let time = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        frames.append(image: extracted.image, time: time)
        if keepImpactClips {
            impactClips.append(pixelBuffer: pixelBuffer, time: time)
        }
        frameCounter += 1

        var instant = 0.0
        if let previous = previousTimestamp, time > previous {
            instant = 1.0 / (time - previous)
        }
        previousTimestamp = time

        if frameCounter % 24 == 0 {
            let fps = instant
            let analysis = CGSize(width: CGFloat(extracted.image.width), height: CGFloat(extracted.image.height))
            let buffer = CGSize(width: CGFloat(extracted.bufferWidth), height: CGFloat(extracted.bufferHeight))
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if fps > 1 { self.measuredFPS = fps }
                if self.analysisSize != analysis { self.analysisSize = analysis }
                if self.bufferSize != buffer { self.bufferSize = buffer }
            }
        }
    }

    private static func angle(for orientation: UIDeviceOrientation) -> CGFloat {
        switch orientation {
        case .landscapeLeft:
            return 0
        case .landscapeRight:
            return 180
        case .portraitUpsideDown:
            return 270
        default:
            return 90
        }
    }
}

/// Ring buffer and the simple "the ball moved" trigger. The precise track runs afterwards.
private final class FrameRing {
    private let lock = NSLock()
    private var entries: [(GrayImage, Double)] = []
    private var newest: GrayImage?
    private var isArmed = false
    private var center = Vec2.zero
    private var radius = 12.0
    private var address: GrayImage?
    private var hotCount = 0
    private var impactTime: Double?
    private var delivered = false
    private var handler: (([GrayImage], [Double]) -> Void)?

    func latest() -> GrayImage? {
        lock.lock()
        defer { lock.unlock() }
        return newest
    }

    func snapshot() -> (images: [GrayImage], times: [Double]) {
        lock.lock()
        defer { lock.unlock() }
        return (entries.map(\.0), entries.map(\.1))
    }

    func arm(center: Vec2, radius: Double, handler: @escaping ([GrayImage], [Double]) -> Void) {
        lock.lock()
        self.center = center
        self.radius = max(radius, 4)
        self.handler = handler
        self.address = newest
        self.hotCount = 0
        self.impactTime = nil
        self.delivered = false
        self.isArmed = true
        lock.unlock()
    }

    func disarm() {
        lock.lock()
        isArmed = false
        handler = nil
        lock.unlock()
    }

    func append(image: GrayImage, time: Double) {
        lock.lock()
        newest = image
        entries.append((image, time))
        if entries.count > 160 {
            entries.removeFirst(entries.count - 160)
        }
        guard isArmed, !delivered else {
            lock.unlock()
            return
        }
        if address == nil {
            address = image
            lock.unlock()
            return
        }
        let score = motionScore(image)
        if impactTime == nil {
            if score > 14 {
                hotCount += 1
                if hotCount >= 2 {
                    impactTime = time
                }
            } else {
                hotCount = 0
            }
            lock.unlock()
            return
        }
        let started = impactTime ?? time
        guard time - started >= 0.28 else {
            lock.unlock()
            return
        }
        let clipStart = started - 0.10
        let clip = entries.filter { $0.1 >= clipStart }
        let callback = handler
        delivered = true
        isArmed = false
        handler = nil
        lock.unlock()
        let images = clip.map(\.0)
        let times = clip.map(\.1)
        DispatchQueue.main.async {
            callback?(images, times)
        }
    }

    private func motionScore(_ image: GrayImage) -> Double {
        guard let address, address.width == image.width, address.height == image.height else { return 0 }
        let reach = Int(radius * 2.4)
        let cx = Int(center.x)
        let cy = Int(center.y)
        var sum = 0
        var count = 0
        let y0 = max(0, cy - reach)
        let y1 = min(image.height - 1, cy + reach)
        let x0 = max(0, cx - reach)
        let x1 = min(image.width - 1, cx + reach)
        guard y0 <= y1, x0 <= x1 else { return 0 }
        for y in y0...y1 {
            for x in x0...x1 {
                sum += abs(Int(image.pixel(x, y)) - Int(address.pixel(x, y)))
                count += 1
            }
        }
        guard count > 0 else { return 0 }
        return Double(sum) / Double(count)
    }
}
