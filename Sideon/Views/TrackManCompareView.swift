import GolfLaunchCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct TrackManCompareView: View {
    @Query(sort: \ShotRecord.createdAt, order: .forward) private var shots: [ShotRecord]
    @State private var imported: [TrackManShot] = []
    @State private var warnings: [String] = []
    @State private var offset = 0
    @State private var showImporter = false
    @State private var applied = false

    private var screenshotTour: Bool { CommandLine.arguments.contains("-screenshotTour") }

    private var sideon: [ComparedShot] {
        shots.map {
            ComparedShot(
                club: $0.club,
                createdAt: $0.createdAt,
                ballSpeedMph: $0.ballSpeedMph,
                launchDeg: $0.verticalLaunchDeg,
                directionDeg: $0.horizontal,
                spinRpm: $0.estimatedSpinRpm,
                carryYards: $0.carryYards,
                totalYards: $0.totalYards,
                offlineYards: $0.offlineYards
            )
        }
    }

    private var pairs: [ShotPair] {
        ShotComparison.pairs(sideon: sideon, trackman: imported, offset: offset)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("TrackMan")
                    .font(Theme.display(32))
                    .foregroundStyle(Theme.ink)
                Text("Import a CSV exported from TrackMan. Shots are paired in time order. Shift the pairing if the sessions do not start on the same shot. Apply writes per-club speed, launch and carry factors from the pairs. Raw Sideon shots stay stored.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                Button("Import CSV") { showImporter = true }
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.lime)
                if screenshotTour && imported.isEmpty {
                    Text("Sample session")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.amber)
                }
                ForEach(warnings, id: \.self) { warning in
                    Text(warning).font(.caption).foregroundStyle(Theme.amber)
                }
                Stepper("Shift pairing by \(offset)", value: $offset, in: -12...12)
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                Text("\(pairs.count) matched shots")
                    .font(.caption)
                    .foregroundStyle(Theme.muted)
                VStack(spacing: 8) {
                    ForEach(ShotComparison.errors(pairs), id: \.name) { error in
                        HStack {
                            Text(error.name)
                                .foregroundStyle(Theme.ink)
                            Spacer()
                            Text(String(format: "bias %+.1f", error.bias))
                                .foregroundStyle(Theme.muted)
                            Text(String(format: "rms %.1f", error.rms))
                                .foregroundStyle(Theme.lime)
                                .frame(width: 72, alignment: .trailing)
                        }
                        .font(.caption)
                    }
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Button(applied ? "Calibration applied" : "Apply calibration") {
                    apply()
                }
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Theme.lime, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .foregroundStyle(Color(red: 0.12, green: 0.14, blue: 0.05))
                .disabled(pairs.isEmpty)
            }
            .padding(20)
        }
        .background(Theme.background)
        .navigationTitle("TrackMan")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.commaSeparatedText, .plainText, .text]) { result in
            guard case .success(let url) = result, url.startAccessingSecurityScopedResource() else { return }
            defer { url.stopAccessingSecurityScopedResource() }
            if let text = try? String(contentsOf: url, encoding: .utf8) {
                load(text)
            }
        }
        .onAppear {
            if screenshotTour && imported.isEmpty {
                load(Self.sampleCSV)
            }
        }
    }

    private func load(_ text: String) {
        let parsed = TrackManCSV.parse(text)
        imported = parsed.shots
        warnings = parsed.warnings
        applied = false
    }

    private func apply() {
        let suggestions = ShotComparison.suggestedCorrections(pairs)
        for (club, suggestion) in suggestions {
            let previous = CorrectionStore.correction(for: club)
            if !previous.isActive {
                CorrectionStore.save(suggestion, for: club)
            } else {
                CorrectionStore.save(
                    ClubCorrection(
                        ballSpeedMultiplier: CorrectionFit.blend(previous.ballSpeedMultiplier, suggestion.ballSpeedMultiplier),
                        launchMultiplier: CorrectionFit.blend(previous.launchMultiplier, suggestion.launchMultiplier),
                        carryMultiplier: CorrectionFit.blend(previous.carryMultiplier, suggestion.carryMultiplier),
                        sampleCount: previous.sampleCount + suggestion.sampleCount
                    ),
                    for: club
                )
            }
        }
        applied = true
    }

    static let sampleCSV = """
    Club,Ball Speed,Launch Angle,Launch Direction,Spin Rate,Spin Axis,Carry,Total,Side
    Pitching Wedge,97,24.0,0.2,9400,0,122,128,1
    7 Iron,118,16.0,-0.3,7200,-1,162,170,-2
    Driver,151,11.5,0.4,2800,1,240,255,3
    Driver,164,10.7,2.1,2750,3,265,280,10
    """
}
