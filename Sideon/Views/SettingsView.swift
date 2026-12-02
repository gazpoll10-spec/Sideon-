import GolfLaunchCore
import SwiftData
import SwiftUI

struct SettingsView: View {
    @Query(sort: \ShotRecord.createdAt, order: .reverse) private var shots: [ShotRecord]
    @State private var shareURL: URL?
    @AppStorage("sideon.temperatureC") private var temperatureC = 15.0
    @AppStorage("sideon.altitudeMetres") private var altitudeMetres = 60.0
    @AppStorage("sideon.humidity") private var humidity = 0.70
    @AppStorage("sideon.windMph") private var windMph = 0.0
    @AppStorage("sideon.firmness") private var firmnessRaw = FairwayFirmness.normal.rawValue
    @AppStorage("sideon.cameraDistance") private var cameraDistance = 2.5
    @AppStorage("sideon.flightDirection") private var directionRaw = FlightDirection.imageRight.rawValue
    @AppStorage("sideon.cameraSide") private var sideRaw = CameraSide.rightOfTarget.rawValue

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Defaults for the next session. Distances are in yards and speeds in mph, which is how the game is scored. Temperature and the phone distance stay in metric.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 6) {
                    AdjustRow(title: "Temperature", value: "\(Int(temperatureC.rounded())) °C", decrement: { temperatureC = max(-5, temperatureC - 1) }, increment: { temperatureC = min(40, temperatureC + 1) })
                    AdjustRow(title: "Altitude", value: "\(Int(altitudeMetres.rounded())) m", decrement: { altitudeMetres = max(0, altitudeMetres - 10) }, increment: { altitudeMetres = min(3000, altitudeMetres + 10) })
                    AdjustRow(title: "Humidity", value: "\(Int((humidity * 100).rounded()))%", decrement: { humidity = max(0, humidity - 0.05) }, increment: { humidity = min(1, humidity + 0.05) })
                    AdjustRow(title: "Wind", value: windText, decrement: { windMph = max(-25, windMph - 1) }, increment: { windMph = min(25, windMph + 1) })
                    AdjustRow(title: "Phone distance", value: String(format: "%.1f m", cameraDistance), decrement: { cameraDistance = max(1, cameraDistance - 0.1) }, increment: { cameraDistance = min(6, cameraDistance + 0.1) })
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                Picker("Fairway", selection: firmnessBinding) {
                    ForEach(FairwayFirmness.allCases, id: \.self) { item in
                        Text(item.label).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Flight in the picture", selection: directionBinding) {
                    ForEach(FlightDirection.allCases, id: \.self) { item in
                        Text(item.label).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Phone side", selection: sideBinding) {
                    ForEach(CameraSide.allCases, id: \.self) { item in
                        Text(item.label).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                NavigationLink {
                    TrackManCompareView()
                } label: {
                    Text("Compare with TrackMan")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .foregroundStyle(Theme.ink)
                }
                .buttonStyle(.plain)

                exportButtons

                NavigationLink {
                    ModelCheckView()
                } label: {
                    Text("Check the flight model")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .foregroundStyle(Theme.ink)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 10) {
                    Eyebrow(text: "What to expect")
                    Text(Copy.accuracy)
                    Text(Copy.spinHonesty)
                    Text(Copy.directionHonesty)
                    Text("A regulation ball is 42.67 mm across. That diameter, or a mark of known length in the same plane, is the whole scale. Move the phone after calibrating and the speed moves with it.")
                }
                .font(.footnote)
                .foregroundStyle(Theme.ink.opacity(0.9))
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .padding(20)
        }
        .background(Theme.background)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var exportButtons: some View {
        VStack(spacing: 8) {
            Button("Share shots as JSON") { share(json: true) }
            Button("Share shots as CSV") { share(json: false) }
        }
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(Theme.ink)
        .sheet(isPresented: Binding(
            get: { shareURL != nil },
            set: { if !$0 { shareURL = nil } }
        )) {
            if let shareURL {
                ShareSheet(items: [shareURL])
            }
        }
    }

    private func share(json: Bool) {
        shareURL = json ? (try? ShotExport.json(shots: shots)) : (try? ShotExport.csv(shots: shots))
    }

    private var windText: String {
        if abs(windMph) < 0.5 { return "Still" }
        return String(format: "%.0f mph %@", abs(windMph), windMph > 0 ? "tail" : "head")
    }

    private var firmnessBinding: Binding<FairwayFirmness> {
        Binding(
            get: { FairwayFirmness(rawValue: firmnessRaw) ?? .normal },
            set: { firmnessRaw = $0.rawValue }
        )
    }

    private var directionBinding: Binding<FlightDirection> {
        Binding(
            get: { FlightDirection(rawValue: directionRaw) ?? .imageRight },
            set: { directionRaw = $0.rawValue }
        )
    }

    private var sideBinding: Binding<CameraSide> {
        Binding(
            get: { CameraSide(rawValue: sideRaw) ?? .rightOfTarget },
            set: { sideRaw = $0.rawValue }
        )
    }
}
