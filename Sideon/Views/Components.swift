import GolfLaunchCore
import SwiftUI

struct Eyebrow: View {
    var text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(Theme.muted)
    }
}

struct HonestyNote: View {
    var text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .foregroundStyle(Theme.amber)
                .padding(.top, 1)
            Text(text)
                .font(.footnote)
                .foregroundStyle(Theme.ink.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct StatTile: View {
    var label: String
    var value: String
    var detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Theme.muted)
            Text(value)
                .font(Theme.display(22))
                .foregroundStyle(Theme.ink)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            if let detail {
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct ConfidenceMeter: View {
    var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Measurement confidence")
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                Spacer()
                Text(Format.percent(value))
                    .font(Theme.display(16))
                    .foregroundStyle(Theme.lime)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line)
                    Capsule()
                        .fill(Theme.lime)
                        .frame(width: max(8, geo.size.width * CGFloat(min(max(value, 0), 1))))
                }
            }
            .frame(height: 8)
            Text("This scores the camera fit of speed and launch. The carry still depends on the estimated spin.")
                .font(.caption)
                .foregroundStyle(Theme.muted)
        }
    }
}

struct PrimaryButton: View {
    var title: String
    var systemImage: String?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(Theme.lime, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .foregroundStyle(Color(red: 0.12, green: 0.14, blue: 0.05))
        }
        .buttonStyle(.plain)
    }
}

struct SecondaryButton: View {
    var title: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Theme.line, lineWidth: 1)
                )
                .foregroundStyle(Theme.ink)
        }
        .buttonStyle(.plain)
    }
}

struct AdjustRow: View {
    var title: String
    var value: String
    var decrement: () -> Void
    var increment: () -> Void

    var body: some View {
        HStack {
            Text(title)
                .foregroundStyle(Theme.ink)
            Spacer()
            Button(action: decrement) {
                Image(systemName: "minus")
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.ink)
            Text(value)
                .font(Theme.display(16))
                .frame(minWidth: 72)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.lime)
            Button(action: increment) {
                Image(systemName: "plus")
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.ink)
        }
        .padding(.vertical, 4)
    }
}

struct ClubScroller: View {
    @Binding var club: Club

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Club.allCases, id: \.self) { item in
                    Button {
                        club = item
                    } label: {
                        Text(item.shortName)
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(item == club ? Theme.lime : Theme.raised, in: Capsule())
                            .foregroundStyle(item == club ? Color(red: 0.12, green: 0.14, blue: 0.05) : Theme.ink)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.name)
                }
            }
        }
    }
}

struct TrajectoryPlot: View {
    var samples: [FlightSample]
    var carryYards: Double
    var apexYards: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: "Side view")
            Canvas { context, size in
                let plot = CGRect(x: 36, y: 12, width: size.width - 48, height: size.height - 36)
                let maxX = max(carryYards, samples.map { Units.yards(metres: $0.downrangeMetres) }.max() ?? 1, 1)
                let maxY = max(apexYards, samples.map { Units.yards(metres: $0.heightMetres) }.max() ?? 1, 1) * 1.12

                var ground = Path()
                ground.move(to: CGPoint(x: plot.minX, y: plot.maxY))
                ground.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
                context.stroke(ground, with: .color(Theme.muted.opacity(0.7)), lineWidth: 1)

                func point(_ sample: FlightSample) -> CGPoint {
                    let x = Units.yards(metres: sample.downrangeMetres)
                    let y = Units.yards(metres: sample.heightMetres)
                    return CGPoint(
                        x: plot.minX + plot.width * CGFloat(x / maxX),
                        y: plot.maxY - plot.height * CGFloat(y / maxY)
                    )
                }

                if samples.count >= 2 {
                    var curve = Path()
                    curve.move(to: point(samples[0]))
                    for sample in samples.dropFirst() {
                        curve.addLine(to: point(sample))
                    }
                    context.stroke(curve, with: .color(Theme.lime), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }

                if let apex = samples.max(by: { $0.heightMetres < $1.heightMetres }) {
                    let mark = point(apex)
                    let dot = Path(ellipseIn: CGRect(x: mark.x - 4, y: mark.y - 4, width: 8, height: 8))
                    context.fill(dot, with: .color(Theme.ink))
                }

                context.draw(
                    Text("0").font(.caption2).foregroundColor(Theme.muted),
                    at: CGPoint(x: plot.minX, y: size.height - 10),
                    anchor: .center
                )
                context.draw(
                    Text("\(Format.yards(maxX)) yd").font(.caption2).foregroundColor(Theme.muted),
                    at: CGPoint(x: plot.maxX, y: size.height - 10),
                    anchor: .center
                )
                context.draw(
                    Text("\(Format.yards(maxY))").font(.caption2).foregroundColor(Theme.muted),
                    at: CGPoint(x: 16, y: plot.minY + 4),
                    anchor: .leading
                )
            }
            .frame(height: 220)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text("Height against distance along the shot. Not a measured curve, and not a sidespin shape.")
                .font(.caption)
                .foregroundStyle(Theme.muted)
        }
    }
}

struct PlacementDiagram: View {
    var body: some View {
        Canvas { context, size in
            let midY = size.height * 0.48
            var target = Path()
            target.move(to: CGPoint(x: 24, y: midY))
            target.addLine(to: CGPoint(x: size.width - 24, y: midY))
            context.stroke(
                target,
                with: .color(Theme.muted.opacity(0.8)),
                style: StrokeStyle(lineWidth: 1.5, dash: [5, 5])
            )

            let ball = CGPoint(x: size.width * 0.38, y: midY)
            let ballRect = CGRect(x: ball.x - 7, y: ball.y - 7, width: 14, height: 14)
            context.fill(Path(ellipseIn: ballRect), with: .color(Theme.ink))

            var flight = Path()
            flight.move(to: CGPoint(x: ball.x + 16, y: midY))
            flight.addLine(to: CGPoint(x: size.width - 36, y: midY))
            context.stroke(flight, with: .color(Theme.lime), style: StrokeStyle(lineWidth: 2, lineCap: .round))

            let phone = CGRect(x: ball.x - 18, y: midY + 46, width: 36, height: 58)
            let phonePath = Path(roundedRect: phone, cornerRadius: 6)
            context.fill(phonePath, with: .color(Theme.lime.opacity(0.9)))
            context.draw(
                Text("phone").font(.system(size: 10, weight: .semibold)).foregroundColor(Color(red: 0.12, green: 0.14, blue: 0.05)),
                at: CGPoint(x: phone.midX, y: phone.midY),
                anchor: .center
            )

            var stand = Path()
            stand.move(to: CGPoint(x: ball.x, y: midY + 8))
            stand.addLine(to: CGPoint(x: ball.x, y: phone.minY))
            context.stroke(stand, with: .color(Theme.amber), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))

            context.draw(
                Text("2–3 m").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.amber),
                at: CGPoint(x: ball.x + 36, y: (midY + phone.minY) / 2),
                anchor: .leading
            )
            context.draw(
                Text("target").font(.caption2).foregroundColor(Theme.muted),
                at: CGPoint(x: size.width - 28, y: midY - 14),
                anchor: .trailing
            )
            context.draw(
                Text("ball").font(.caption2).foregroundColor(Theme.muted),
                at: CGPoint(x: ball.x, y: midY - 18),
                anchor: .center
            )
        }
        .frame(height: 180)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityLabel("Top-down diagram. The phone sits two to three metres beside the ball, looking across the target line.")
    }
}
