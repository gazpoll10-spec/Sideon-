import GolfLaunchCore
import SwiftData
import SwiftUI

struct ShotDetailView: View {
    let id: UUID
    @Query(sort: \ShotRecord.createdAt, order: .reverse) private var shots: [ShotRecord]
    @SwiftUI.Environment(\.modelContext) private var modelContext
    @SwiftUI.Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var actualCarryText = ""
    @State private var actualOfflineText = ""
    @AppStorage("sideon.normalise") private var normalise = false
    @AppStorage("sideon.useCalibration") private var useCalibration = true
    @AppStorage("sideon.ballType") private var ballRaw = BallType.premium.rawValue
    @AppStorage("sideon.correctionRevision") private var correctionRevision = 0
    @ObservedObject private var screenshots = ScreenshotDirector.shared

    private var shot: ShotRecord? {
        shots.first { $0.id == id }
    }

    var body: some View {
        Group {
            if let shot {
                content(shot)
            } else {
                VStack(spacing: 12) {
                    ProgressView().tint(Theme.lime)
                    Text("Opening the shot")
                        .foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Theme.background)
        .navigationTitle(shot?.club.name ?? "Shot")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if shot != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Delete", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .confirmationDialog("Delete this shot?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let shot {
                    modelContext.delete(shot)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func content(_ shot: ShotRecord) -> some View {
        let figures = figures(for: shot)
        return ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    if figures.normalised { NormalisedBadge() }
                    if figures.calibrated { CalibratedBadge() }
                }
                .id("carry")
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(Format.yards(figures.carryYards))
                        .font(Theme.display(72))
                        .foregroundStyle(Theme.ink)
                    Text("yd carry")
                        .font(.title3)
                        .foregroundStyle(Theme.muted)
                }
                Text("\(Format.yards(figures.totalYards)) yd total · \(Format.yards(figures.rollYards)) yd roll · \(Format.offline(figures.offlineYards))")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                if figures.normalised || figures.calibrated {
                    Text("Raw carry \(Format.yards(figures.rawCarryYards)) yd")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                Toggle("Normalise", isOn: $normalise)
                    .tint(Theme.lime)
                    .font(.subheadline)
                Toggle("Use club calibration", isOn: $useCalibration)
                    .tint(Theme.lime)
                    .font(.subheadline)

                HonestyNote(text: Copy.spinHonesty)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    StatTile(label: "Ball speed", value: Format.speed(shot.ballSpeedMph) + " mph")
                    StatTile(label: "Launch", value: Format.degrees(shot.verticalLaunchDeg))
                    StatTile(
                        label: "Direction",
                        value: Format.direction(degrees: shot.horizontal, confidence: shot.directionConfidence),
                        detail: Copy.directionHonesty
                    )
                    StatTile(label: "Apex", value: Format.yards(figures.apexYards) + " yd")
                    StatTile(label: "Descent", value: Format.degrees(figures.descentAngleDeg))
                    StatTile(label: "Hang", value: String(format: "%.1f s", figures.flightTimeSeconds))
                    StatTile(
                        label: "Spin",
                        value: Format.rpm(shot.estimatedSpinRpm) + " rpm",
                        detail: "Estimated for a \(shot.club.name.lowercased()). Not measured."
                    )
                    StatTile(
                        label: "Club speed",
                        value: Format.speed(shot.impliedClubSpeedMph) + " mph",
                        detail: "Implied, smash \(String(format: "%.2f", shot.assumedSmashFactor)). \(Copy.clubSpeedHonesty)"
                    )
                }

                ConfidenceMeter(value: shot.measurementConfidence)

                if abs(figures.offlineYards) >= 1, shot.directionResolved {
                    Text("Landing \(Format.offline(figures.offlineYards)). The plan view bends with an estimated spin axis. Sidespin was not measured.")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }

                if !shot.cameraPlacement.isTrackingSetup {
                    Text("Filmed face-on. The replay can show the face closing. Ball speed and launch from this angle may be less accurate than side-on.")
                        .font(.footnote)
                        .foregroundStyle(Theme.amber)
                }
                ImpactReplayView(shot: shot)
                    .id("replay")

                TrajectoryPlot(
                    samples: figures.samples,
                    carryYards: figures.carryYards,
                    apexYards: figures.apexYards
                )
                .id("trajectory")

                TopDownPlot(
                    samples: figures.samples,
                    carryYards: figures.carryYards,
                    offlineYards: figures.offlineYards,
                    finishAlongTargetYards: figures.finishAlongTargetYards,
                    finishOfflineYards: figures.finishOfflineYards
                )
                .id("topdown")

                actualSection(shot)
                    .id("actual")

                Text(conditionsLine(shot))
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .onAppear { scrollToPlot(proxy) }
        .onChange(of: screenshots.anchor) { _, _ in scrollToPlot(proxy) }
        }
    }

    private func scrollToPlot(_ proxy: ScrollViewProxy) {
        let target: String?
        switch screenshots.anchor {
        case "trajectory": target = "trajectory"
        case "topdown": target = "topdown"
        case "actual": target = "actual"
        case "carry": target = "carry"
        case "replay": target = "replay"
        default: target = nil
        }
        guard let target else { return }
        DispatchQueue.main.async {
            proxy.scrollTo(target, anchor: .top)
        }
    }

    private func figures(for shot: ShotRecord) -> ShotFigures {
        _ = correctionRevision
        return ShotFigures.make(
            shot: shot,
            normalise: normalise,
            useCalibration: useCalibration,
            ball: BallType(rawValue: ballRaw) ?? .premium,
            correction: CorrectionStore.correction(for: shot.club)
        )
    }

    private func actualSection(_ shot: ShotRecord) -> some View {
        let correction = CorrectionStore.correction(for: shot.club)
        return VStack(alignment: .leading, spacing: 10) {
            Eyebrow(text: "Actual carry")
            TextField("Carry yards", text: $actualCarryText)
                .keyboardType(.decimalPad)
                .textFieldStyle(.roundedBorder)
            TextField("Offline yards, right positive (optional)", text: $actualOfflineText)
                .keyboardType(.numbersAndPunctuation)
                .textFieldStyle(.roundedBorder)
            Button("Save actual") { saveActual(shot) }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.lime)
            Text(correction.isActive
                 ? "\(shot.club.name) · speed ×\(String(format: "%.3f", correction.ballSpeedMultiplier)) · launch ×\(String(format: "%.3f", correction.launchMultiplier)) · carry ×\(String(format: "%.3f", correction.carryMultiplier)) · \(correction.sampleCount) shots"
                 : "No club correction yet. An actual carry moves the carry factor part of the way, and stays inside 0.85–1.15.")
                .font(.caption)
                .foregroundStyle(Theme.muted)
            if correction.isActive {
                Button("Reset \(shot.club.shortName) calibration") {
                    CorrectionStore.reset(shot.club)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.amber)
            }
        }
        .padding(14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onAppear {
            if actualCarryText.isEmpty, let value = shot.actualCarryYards {
                actualCarryText = String(format: "%.0f", value)
            }
            if actualOfflineText.isEmpty, let value = shot.actualOfflineYards {
                actualOfflineText = String(format: "%.1f", value)
            }
        }
    }

    private func saveActual(_ shot: ShotRecord) {
        guard let carry = Double(actualCarryText), carry > 1 else { return }
        let offline = Double(actualOfflineText)
        shot.actualCarryYards = carry
        shot.actualOfflineYards = offline
        let updated = CorrectionFit.incorporate(
            previous: CorrectionStore.correction(for: shot.club),
            predictedBallSpeed: shot.ballSpeedMph,
            predictedLaunchDeg: shot.verticalLaunchDeg,
            predictedCarry: shot.carryYards,
            referenceBallSpeed: nil,
            referenceLaunchDeg: nil,
            referenceCarry: carry
        )
        CorrectionStore.save(updated, for: shot.club)
        try? modelContext.save()
    }

    private func conditionsLine(_ shot: ShotRecord) -> String {
        let windMph = Units.mph(metresPerSecond: shot.windMps)
        let wind: String
        if abs(windMph) < 0.5 {
            wind = "still air"
        } else {
            wind = String(format: "%.0f mph %@", abs(windMph), windMph > 0 ? "tailwind" : "headwind")
        }
        return "\(shot.club.name) · \(shot.source.label) · \(Int(shot.frameRate.rounded())) fps · \(shot.framesUsed) samples · \(Int(shot.temperatureC.rounded()))°C · \(Int(shot.altitudeMetres.rounded())) m · \(Int((shot.relativeHumidity * 100).rounded()))% humidity · \(wind) · \(shot.firmness.label.lowercased()) fairway"
    }
}
