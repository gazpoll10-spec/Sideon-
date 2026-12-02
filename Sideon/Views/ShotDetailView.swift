import GolfLaunchCore
import SwiftData
import SwiftUI

struct ShotDetailView: View {
    let id: UUID
    @Query(sort: \ShotRecord.createdAt, order: .reverse) private var shots: [ShotRecord]
    @SwiftUI.Environment(\.modelContext) private var modelContext
    @SwiftUI.Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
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
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(Format.yards(shot.carryYards))
                        .font(Theme.display(72))
                        .foregroundStyle(Theme.ink)
                    Text("yd carry")
                        .font(.title3)
                        .foregroundStyle(Theme.muted)
                }
                Text("\(Format.yards(shot.totalYards)) yd total · \(Format.yards(shot.rollYards)) yd roll")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)

                HonestyNote(text: Copy.spinHonesty)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    StatTile(label: "Ball speed", value: Format.speed(shot.ballSpeedMph) + " mph")
                    StatTile(label: "Launch", value: Format.degrees(shot.verticalLaunchDeg))
                    StatTile(
                        label: "Direction",
                        value: Format.direction(degrees: shot.horizontal, confidence: shot.directionConfidence),
                        detail: Copy.directionHonesty
                    )
                    StatTile(label: "Apex", value: Format.yards(shot.apexYards) + " yd")
                    StatTile(label: "Descent", value: Format.degrees(shot.descentAngleDeg))
                    StatTile(label: "Hang", value: String(format: "%.1f s", shot.flightTimeSeconds))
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

                if abs(shot.offlineYards) >= 1, shot.directionResolved {
                    Text("Landing \(Format.yards(abs(shot.offlineYards))) yd \(shot.offlineYards > 0 ? "right" : "left") of the target line, if that direction hint is real. There is no sidespin in the model.")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }

                TrajectoryPlot(
                    samples: shot.trajectory,
                    carryYards: shot.carryYards,
                    apexYards: shot.apexYards
                )
                .id("trajectory")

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
        guard screenshots.anchor == "trajectory" else { return }
        DispatchQueue.main.async {
            proxy.scrollTo("trajectory", anchor: .top)
        }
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
