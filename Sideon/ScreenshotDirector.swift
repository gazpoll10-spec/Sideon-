import Foundation
import GolfLaunchCore
import os
import SwiftData
import SwiftUI

/// Drives the real interface through the screens a screenshot run needs.
/// Launch the app with `-screenshotTour`. Sample shots are inserted into SwiftData
/// and the flight numbers come from `FlightModel`, the same model a saved shot uses.
@MainActor
final class ScreenshotDirector: ObservableObject {
    static let shared = ScreenshotDirector()

    let enabled = CommandLine.arguments.contains("-screenshotTour")

    @Published var anchor: String?

    private var path: Binding<NavigationPath>?
    private var clubFilter: Binding<String>?
    private var tour: Task<Void, Never>?
    private let log = Logger(subsystem: "app.sideon.monitor", category: "screenshot")

    private var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    private var statusURL: URL { documents.appendingPathComponent("screenshot-status.txt") }
    private var commandURL: URL { documents.appendingPathComponent("screenshot-command.txt") }

    func attach(path: Binding<NavigationPath>, clubFilter: Binding<String>) {
        self.path = path
        self.clubFilter = clubFilter
    }

    func startIfNeeded(context: ModelContext) {
        guard enabled, tour == nil else { return }
        tour = Task { @MainActor in
            await self.run(context)
        }
    }

    private func run(_ context: ModelContext) async {
        UserDefaults.standard.set(false, forKey: "sideon.normalise")
        write("booting")
        try? await Task.sleep(nanoseconds: 400_000_000)
        let featured: UUID
        do {
            featured = try await seed(context)
            try context.save()
        } catch {
            write("error \(error)")
            log.error("Screenshot seed failed")
            return
        }
        try? await Task.sleep(nanoseconds: 1_500_000_000)

        show([])
        setClubFilter("all")
        try? await Task.sleep(nanoseconds: 400_000_000)
        await signal("history")

        setClubFilter(Club.driver.rawValue)
        try? await Task.sleep(nanoseconds: 500_000_000)
        await signal("history-driver")

        setClubFilter("all")
        anchor = nil
        show([.setup])
        try? await Task.sleep(nanoseconds: 800_000_000)
        await signal("setup")

        // Pop and push again so SetupView is created with the calibration anchor
        // already set. Changing the anchor on the existing screen did not scroll.
        anchor = "calibration"
        show([])
        try? await Task.sleep(nanoseconds: 350_000_000)
        show([.setup])
        try? await Task.sleep(nanoseconds: 900_000_000)
        await signal("setup-calibration")

        anchor = nil
        show([.capture(screenshotDraft)])
        try? await Task.sleep(nanoseconds: 1_600_000_000)
        await signal("capture")

        anchor = nil
        show([.shot(featured)])
        try? await Task.sleep(nanoseconds: 900_000_000)
        await signal("detail")

        anchor = "replay"
        try? await Task.sleep(nanoseconds: 1_400_000_000)
        await signal("detail-replay")

        anchor = "trajectory"
        try? await Task.sleep(nanoseconds: 800_000_000)
        await signal("detail-trajectory")

        UserDefaults.standard.set(true, forKey: "sideon.normalise")
        UserDefaults.standard.set(BallType.premium.rawValue, forKey: "sideon.ballType")
        anchor = "topdown"
        try? await Task.sleep(nanoseconds: 900_000_000)
        await signal("detail-topdown")

        anchor = "carry"
        try? await Task.sleep(nanoseconds: 700_000_000)
        await signal("detail-normalised")

        if let shot = featuredShot(in: context, id: featured) {
            let correction = CorrectionFit.incorporate(
                previous: .identity,
                predictedBallSpeed: shot.ballSpeedMph,
                predictedLaunchDeg: shot.verticalLaunchDeg,
                predictedCarry: shot.carryYards,
                referenceBallSpeed: nil,
                referenceLaunchDeg: nil,
                referenceCarry: 265
            )
            CorrectionStore.save(correction, for: .driver)
            try? context.save()
        }
        anchor = "actual"
        try? await Task.sleep(nanoseconds: 800_000_000)
        await signal("detail-actual")

        setClubFilter(Club.driver.rawValue)
        anchor = "dispersion"
        show([])
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        await signal("history-dispersion")

        anchor = "normalise"
        show([.setup])
        try? await Task.sleep(nanoseconds: 900_000_000)
        await signal("setup-normalise")

        show([.trackman])
        try? await Task.sleep(nanoseconds: 900_000_000)
        await signal("trackman")

        anchor = "cameraView"
        show([.setup])
        try? await Task.sleep(nanoseconds: 800_000_000)
        await signal("setup-camera")

        write("done")
    }

    private func featuredShot(in context: ModelContext, id: UUID) -> ShotRecord? {
        let all = (try? context.fetch(FetchDescriptor<ShotRecord>())) ?? []
        return all.first { $0.id == id }
    }

    private func show(_ routes: [Route]) {
        guard let path else {
            write("error navigation is not attached")
            return
        }
        var next = NavigationPath()
        for route in routes {
            next.append(route)
        }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            path.wrappedValue = next
        }
    }

    private func setClubFilter(_ value: String) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            clubFilter?.wrappedValue = value
        }
    }

    private var screenshotDraft: SessionDraft {
        SessionDraft(
            club: .driver,
            temperatureC: 15,
            altitudeMetres: 60,
            relativeHumidity: 0.70,
            windMph: 0,
            firmness: .normal,
            cameraDistanceMetres: 2.5,
            flightDirection: .imageRight,
            cameraSide: .rightOfTarget,
            cameraPlacement: .sideOn
        )
    }

    @discardableResult
    private func seed(_ context: ModelContext) async throws -> UUID {
        let existing = try context.fetch(FetchDescriptor<ShotRecord>())
        for shot in existing {
            context.delete(shot)
        }
        let now = Date()
        let featured = makeRecord(
            club: .driver,
            ballSpeedMph: 167,
            launchDeg: 10.9,
            horizontalDeg: 2.4,
            confidence: 0.91,
            directionConfidence: 0.72,
            createdAt: now,
            source: .live,
            frameRate: 240,
            framesUsed: 9
        )
        let others = [
            makeRecord(
                club: .driver,
                ballSpeedMph: 154,
                launchDeg: 11.8,
                horizontalDeg: nil,
                confidence: 0.78,
                directionConfidence: 0.2,
                createdAt: now.addingTimeInterval(-5 * 3600),
                source: .live,
                frameRate: 240,
                framesUsed: 6
            ),
            makeRecord(
                club: .iron7,
                ballSpeedMph: 120,
                launchDeg: 16.3,
                horizontalDeg: nil,
                confidence: 0.84,
                directionConfidence: 0.15,
                createdAt: now.addingTimeInterval(-26 * 3600),
                source: .video,
                frameRate: 120,
                framesUsed: 8
            ),
            makeRecord(
                club: .pitchingWedge,
                ballSpeedMph: 99,
                launchDeg: 24.5,
                horizontalDeg: nil,
                confidence: 0.73,
                directionConfidence: 0.1,
                createdAt: now.addingTimeInterval(-50 * 3600),
                source: .live,
                frameRate: 240,
                framesUsed: 5
            )
        ]
        featured.actualCarryYards = 265
        featured.actualOfflineYards = 8
        if let sample = try? await ImpactClipWriter.makeSampleClip() {
            let stored = ClipLibrary.url(for: "\(featured.id.uuidString).mp4")
            try? FileManager.default.removeItem(at: stored)
            try? FileManager.default.copyItem(at: sample.url, to: stored)
            featured.clipFileName = "\(featured.id.uuidString).mp4"
            featured.impactFrameIndex = sample.impactIndex
            featured.replayFrameCount = sample.frameCount
            featured.impactTimeSeconds = Double(sample.impactIndex) / 240
            featured.frameRate = 240
        }
        context.insert(featured)
        for record in others {
            context.insert(record)
        }
        return featured.id
    }

    private func makeRecord(
        club: Club,
        ballSpeedMph: Double,
        launchDeg: Double,
        horizontalDeg: Double?,
        confidence: Double,
        directionConfidence: Double,
        createdAt: Date,
        source: ShotSource,
        frameRate: Double,
        framesUsed: Int
    ) -> ShotRecord {
        let conditions = GolfLaunchCore.Environment(
            temperatureC: 15,
            altitudeMetres: 60,
            relativeHumidity: 0.70,
            windAlongTargetMps: 0,
            firmness: .normal
        )
        let spin = SpinEstimator.backspinRpm(club: club, ballSpeedMph: ballSpeedMph, launchDeg: launchDeg)
        let horizontal = horizontalDeg ?? 0
        let flight = FlightModel.predict(
            ballSpeedMph: ballSpeedMph,
            verticalLaunchDeg: launchDeg,
            horizontalLaunchDeg: horizontal,
            spinRpm: spin,
            spinAxisDeg: horizontalDeg == nil ? 0 : SpinAxisEstimator.estimatedDegrees(horizontalLaunchDeg: horizontal),
            environment: conditions
        )
        let measured = MeasuredShot(
            club: club,
            ballSpeedMph: ballSpeedMph,
            verticalLaunchDeg: launchDeg,
            horizontalLaunchDeg: horizontalDeg,
            directionConfidence: directionConfidence,
            measurementConfidence: confidence,
            estimatedSpinRpm: spin,
            impliedClubSpeedMph: SpinEstimator.impliedClubSpeedMph(ballSpeedMph: ballSpeedMph, club: club),
            assumedSmashFactor: club.assumedSmashFactor,
            flight: flight,
            framesUsed: framesUsed,
            residualMetres: 0.03,
            addressFrames: 10
        )
        let record = ShotRecord(shot: measured, source: source, frameRate: frameRate, conditions: conditions)
        record.createdAt = createdAt
        return record
    }

    private func signal(_ step: String) async {
        try? FileManager.default.removeItem(at: commandURL)
        write(step)
        log.info("Ready for \(step, privacy: .public)")
        while !Task.isCancelled {
            if let text = try? String(contentsOf: commandURL, encoding: .utf8), text.contains("next") {
                try? FileManager.default.removeItem(at: commandURL)
                return
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    private func write(_ step: String) {
        do {
            try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
            try (step + "\n").write(to: statusURL, atomically: true, encoding: .utf8)
        } catch {
            log.error("Could not write screenshot status: \(error.localizedDescription, privacy: .public)")
        }
    }
}
