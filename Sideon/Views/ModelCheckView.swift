import GolfLaunchCore
import SwiftUI

/// A manual run of the same flight model, with no camera and no saved shot.
struct ModelCheckView: View {
    @State private var club: Club = .driver
    @State private var speed = 167.0
    @State private var launch = 10.9
    @State private var horizontal = 0.0
    @State private var temperature = 20.0
    @State private var altitude = 0.0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Model check")
                    .font(Theme.display(32))
                    .foregroundStyle(Theme.ink)
                HonestyNote(text: "Nothing here was filmed. Spin is the estimate for the club, and the curve is the same flight model Sideon uses after a real capture. The reference check is a driver at 167 mph, 10.9° and about 2700 rpm, which should carry in the mid-270s at 20°C and sea level.")

                ClubScroller(club: $club)

                slider("Ball speed", value: $speed, range: 40...200, step: 1, text: Format.speed(speed) + " mph")
                slider("Launch", value: $launch, range: 0...45, step: 0.1, text: Format.degrees(launch))
                slider("Direction", value: $horizontal, range: -15...15, step: 0.5, text: Format.degrees(horizontal))
                slider("Temperature", value: $temperature, range: -5...40, step: 1, text: "\(Int(temperature.rounded())) °C")
                slider("Altitude", value: $altitude, range: 0...2500, step: 10, text: "\(Int(altitude.rounded())) m")

                let spin = SpinEstimator.backspinRpm(club: club, ballSpeedMph: speed, launchDeg: launch)
                let flight = FlightModel.predict(
                    ballSpeedMph: speed,
                    verticalLaunchDeg: launch,
                    horizontalLaunchDeg: horizontal,
                    spinRpm: spin,
                    environment: GolfLaunchCore.Environment(
                        temperatureC: temperature,
                        altitudeMetres: altitude,
                        relativeHumidity: 0.5,
                        windAlongTargetMps: 0,
                        firmness: .normal
                    )
                )

                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(Format.yards(flight.carryYards))
                        .font(Theme.display(64))
                        .foregroundStyle(Theme.ink)
                    Text("yd carry")
                        .foregroundStyle(Theme.muted)
                }
                Text("\(Format.yards(flight.totalYards)) total · \(Format.yards(flight.apexYards)) apex · \(Format.degrees(flight.descentAngleDeg)) descent · \(Format.rpm(spin)) rpm estimated")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                TrajectoryPlot(samples: flight.samples, carryYards: flight.carryYards, apexYards: flight.apexYards)

                Text("Implied club speed \(Format.speed(SpinEstimator.impliedClubSpeedMph(ballSpeedMph: speed, club: club))) mph at smash \(String(format: "%.2f", club.assumedSmashFactor)). \(Copy.clubSpeedHonesty)")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            .padding(20)
        }
        .background(Theme.background)
        .navigationTitle("Model")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).foregroundStyle(Theme.ink)
                Spacer()
                Text(text).foregroundStyle(Theme.lime).font(Theme.display(16))
            }
            Slider(value: value, in: range, step: step).tint(Theme.lime)
        }
    }
}
