import GolfLaunchCore
import SwiftUI

struct SetupView: View {
    var onContinue: (SessionDraft, SetupDestination) -> Void

    @AppStorage("sideon.club") private var clubRaw = Club.driver.rawValue
    @AppStorage("sideon.temperatureC") private var temperatureC = 15.0
    @AppStorage("sideon.altitudeMetres") private var altitudeMetres = 60.0
    @AppStorage("sideon.humidity") private var humidity = 0.70
    @AppStorage("sideon.windMph") private var windMph = 0.0
    @AppStorage("sideon.firmness") private var firmnessRaw = FairwayFirmness.normal.rawValue
    @AppStorage("sideon.cameraDistance") private var cameraDistance = 2.5
    @AppStorage("sideon.flightDirection") private var directionRaw = FlightDirection.imageRight.rawValue
    @AppStorage("sideon.cameraSide") private var sideRaw = CameraSide.rightOfTarget.rawValue
    @AppStorage("sideon.cameraView") private var cameraViewRaw = CameraPlacement.sideOn.rawValue
    @AppStorage("sideon.keepClips") private var keepClips = true
    @AppStorage("sideon.clipKeepCount") private var clipKeepCount = 24
    @AppStorage("sideon.normalise") private var normalise = false
    @AppStorage("sideon.ballType") private var ballRaw = BallType.premium.rawValue
    @ObservedObject private var screenshots = ScreenshotDirector.shared

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Place the phone")
                        .font(Theme.display(32))
                        .foregroundStyle(Theme.ink)
                    Text("Side-on, on a tripod, lens about level with the ball. Leave the zoom at 1× and don't move the phone after you calibrate.")
                        .font(.body)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                PlacementDiagram()
                VStack(alignment: .leading, spacing: 10) {
                    guideRow("1", "Two to three metres from the ball, square to the target line. Closer if the ball is a tiny dot.")
                    guideRow("2", "Give the ball room to travel across the frame. The useful part is the first few frames after it leaves.")
                    guideRow("3", "A white ball on a dark mat is the easy case. Indoor light is fine if the shutter stays short.")
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                VStack(alignment: .leading, spacing: 10) {
                    Eyebrow(text: "Club")
                    ClubScroller(club: clubBinding)
                    Text("The club only sets the spin estimate and the implied smash factor. It is not detected.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(text: "Air and ground")
                    AdjustRow(title: "Temperature", value: "\(Int(temperatureC.rounded())) °C", decrement: { temperatureC = max(-5, temperatureC - 1) }, increment: { temperatureC = min(40, temperatureC + 1) })
                    AdjustRow(title: "Altitude", value: "\(Int(altitudeMetres.rounded())) m", decrement: { altitudeMetres = max(0, altitudeMetres - 10) }, increment: { altitudeMetres = min(3000, altitudeMetres + 10) })
                    AdjustRow(title: "Humidity", value: "\(Int((humidity * 100).rounded()))%", decrement: { humidity = max(0, humidity - 0.05) }, increment: { humidity = min(1, humidity + 0.05) })
                    AdjustRow(title: "Wind", value: windText, decrement: { windMph = max(-25, windMph - 1) }, increment: { windMph = min(25, windMph + 1) })
                    AdjustRow(title: "Phone distance", value: String(format: "%.1f m", cameraDistance), decrement: { cameraDistance = max(1, cameraDistance - 0.1) }, increment: { cameraDistance = min(6, cameraDistance + 0.1) })
                    Picker("Fairway", selection: firmnessBinding) {
                        ForEach(FairwayFirmness.allCases, id: \.self) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text("Wind is along the target. Positive is a tailwind. Fairway firmness only changes the roll estimate.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .id("calibration")

                VStack(alignment: .leading, spacing: 10) {
                    Eyebrow(text: "Which way is the target")
                    Picker("Flight", selection: directionBinding) {
                        ForEach(FlightDirection.allCases, id: \.self) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    Picker("Side", selection: sideBinding) {
                        ForEach(CameraSide.allCases, id: \.self) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text("Flies left or right is as you look at the picture. The phone side only affects the weak left-right hint.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Eyebrow(text: "Camera position")
                    Picker("View", selection: cameraViewBinding) {
                        ForEach(CameraPlacement.allCases, id: \.self) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text((CameraPlacement(rawValue: cameraViewRaw) ?? .sideOn).guidance)
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                    Toggle("Keep impact clips", isOn: $keepClips)
                        .tint(Theme.lime)
                    Stepper("Keep the latest \(clipKeepCount)", value: $clipKeepCount, in: 5...60)
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                    Text("Each shot can keep about a second around impact, encoded as a small movie. Older clips are deleted past this count.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .id("cameraView")

                VStack(alignment: .leading, spacing: 10) {
                    Eyebrow(text: "Normalise")
                    Toggle("Normalise", isOn: $normalise)
                        .tint(Theme.lime)
                    Picker("Ball", selection: ballBinding) {
                        ForEach(BallType.allCases, id: \.self) { item in
                            Text(item.label).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text("Shows carry at sea level, 20°C and no wind, on a flat lie. Premium is the tour ball this model was tuned for. Range balls are shortened. Measured speed and launch stay as filmed, and the raw carry stays on the shot.")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                .padding(14)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .id("normalise")

                HonestyNote(text: Copy.spinHonesty)
                PrimaryButton(title: "Open the camera", systemImage: "camera") {
                    onContinue(draft, .camera)
                }
                SecondaryButton(title: "Analyse a video") {
                    onContinue(draft, .video)
                }
            }
            .padding(20)
        }
        .background(Theme.background)
        .navigationTitle("Setup")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: screenshots.anchor) {
            guard let anchor = screenshots.anchor, anchor == "calibration" || anchor == "normalise" || anchor == "cameraView" else { return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            proxy.scrollTo(anchor, anchor: .top)
        }
        }
    }

    private var windText: String {
        if abs(windMph) < 0.5 { return "Still" }
        let name = windMph > 0 ? "tail" : "head"
        return String(format: "%.0f mph %@", abs(windMph), name)
    }

    private var draft: SessionDraft {
        SessionDraft(
            club: Club(rawValue: clubRaw) ?? .driver,
            temperatureC: temperatureC,
            altitudeMetres: altitudeMetres,
            relativeHumidity: humidity,
            windMph: windMph,
            firmness: FairwayFirmness(rawValue: firmnessRaw) ?? .normal,
            cameraDistanceMetres: cameraDistance,
            flightDirection: FlightDirection(rawValue: directionRaw) ?? .imageRight,
            cameraSide: CameraSide(rawValue: sideRaw) ?? .rightOfTarget,
            cameraPlacement: CameraPlacement(rawValue: cameraViewRaw) ?? .sideOn
        )
    }

    private var clubBinding: Binding<Club> {
        Binding(
            get: { Club(rawValue: clubRaw) ?? .driver },
            set: { clubRaw = $0.rawValue }
        )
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

    private var ballBinding: Binding<BallType> {
        Binding(
            get: { BallType(rawValue: ballRaw) ?? .premium },
            set: { ballRaw = $0.rawValue }
        )
    }

    private var cameraViewBinding: Binding<CameraPlacement> {
        Binding(
            get: { CameraPlacement(rawValue: cameraViewRaw) ?? .sideOn },
            set: { cameraViewRaw = $0.rawValue }
        )
    }

    private var sideBinding: Binding<CameraSide> {
        Binding(
            get: { CameraSide(rawValue: sideRaw) ?? .rightOfTarget },
            set: { sideRaw = $0.rawValue }
        )
    }

    private func guideRow(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .font(Theme.display(16))
                .foregroundStyle(Theme.lime)
                .frame(width: 18)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.ink.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
