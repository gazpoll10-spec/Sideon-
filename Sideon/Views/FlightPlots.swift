import GolfLaunchCore
import SwiftUI

struct NormalisedBadge: View {
    var body: some View {
        Text("Normalised")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.lime.opacity(0.18), in: Capsule())
            .foregroundStyle(Theme.lime)
    }
}

struct CalibratedBadge: View {
    var body: some View {
        Text("Calibrated")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.amber.opacity(0.18), in: Capsule())
            .foregroundStyle(Theme.amber)
    }
}

struct TopDownPlot: View {
    var samples: [FlightSample]
    var carryYards: Double
    var offlineYards: Double
    var finishAlongTargetYards: Double
    var finishOfflineYards: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: "Top view")
            Canvas { context, size in
                let plot = CGRect(x: 44, y: 16, width: size.width - 60, height: size.height - 36)
                let points = samples.map {
                    (along: Units.yards(metres: $0.alongTargetMetres), offline: Units.yards(metres: $0.offlineMetres))
                }
                let maxAlong = max(50, finishAlongTargetYards, points.map(\.along).max() ?? 0, carryYards) * 1.08
                let maxOffline = max(12, abs(finishOfflineYards), abs(offlineYards), points.map { abs($0.offline) }.max() ?? 0) * 1.45

                func locate(along: Double, offline: Double) -> CGPoint {
                    let y = plot.maxY - plot.height * CGFloat(along / maxAlong)
                    let x = plot.midX + (plot.width * 0.5) * CGFloat(offline / maxOffline)
                    return CGPoint(x: x, y: y)
                }

                var target = Path()
                target.move(to: locate(along: 0, offline: 0))
                target.addLine(to: locate(along: maxAlong, offline: 0))
                context.stroke(target, with: .color(Theme.muted.opacity(0.85)), style: StrokeStyle(lineWidth: 1.2, dash: [4, 4]))

                var marker = 50.0
                while marker < maxAlong {
                    let at = locate(along: marker, offline: 0)
                    var tick = Path()
                    tick.move(to: CGPoint(x: at.x - 6, y: at.y))
                    tick.addLine(to: CGPoint(x: at.x + 6, y: at.y))
                    context.stroke(tick, with: .color(Theme.muted.opacity(0.7)), lineWidth: 1)
                    context.draw(
                        Text("\(Int(marker))").font(.caption2).foregroundColor(Theme.muted),
                        at: CGPoint(x: plot.minX - 8, y: at.y),
                        anchor: .trailing
                    )
                    marker += 50
                }

                if points.count >= 2 {
                    var curve = Path()
                    curve.move(to: locate(along: points[0].along, offline: points[0].offline))
                    for point in points.dropFirst() {
                        curve.addLine(to: locate(along: point.along, offline: point.offline))
                    }
                    context.stroke(curve, with: .color(Theme.lime), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                }

                let landing = locate(along: carryYards * cos(atan2(offlineYards, max(carryYards, 0.001))), offline: offlineYards)
                let carryDot = Path(ellipseIn: CGRect(x: landing.x - 5, y: landing.y - 5, width: 10, height: 10))
                context.fill(carryDot, with: .color(Theme.lime))

                let finish = locate(along: finishAlongTargetYards, offline: finishOfflineYards)
                var roll = Path()
                roll.move(to: landing)
                roll.addLine(to: finish)
                context.stroke(roll, with: .color(Theme.amber), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                let finishDot = Path(ellipseIn: CGRect(x: finish.x - 4, y: finish.y - 4, width: 8, height: 8))
                context.stroke(finishDot, with: .color(Theme.amber), lineWidth: 2)
                context.draw(
                    Text(Format.offline(finishOfflineYards)).font(.caption.weight(.semibold)).foregroundColor(Theme.ink),
                    at: CGPoint(x: min(max(finish.x, plot.minX + 28), plot.maxX - 8), y: finish.y - 14),
                    anchor: .bottom
                )
            }
            .frame(height: 260)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text("Target line down the middle. Lime is carry, amber is the roll-out. The bend is an estimated spin-axis tilt, not measured sidespin.")
                .font(.caption)
                .foregroundStyle(Theme.muted)
        }
    }
}

struct DispersionPlot: View {
    var shots: [(carry: Double, offline: Double, total: Double)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: "Dispersion")
            Canvas { context, size in
                let plot = CGRect(x: 36, y: 12, width: size.width - 48, height: size.height - 28)
                let maxAlong = max(50, shots.map(\.total).max() ?? 0, shots.map(\.carry).max() ?? 0) * 1.12
                let maxOffline = max(15, shots.map { abs($0.offline) }.max() ?? 0) * 1.6
                func locate(along: Double, offline: Double) -> CGPoint {
                    CGPoint(
                        x: plot.midX + (plot.width * 0.5) * CGFloat(offline / maxOffline),
                        y: plot.maxY - plot.height * CGFloat(along / max(maxAlong, 1))
                    )
                }
                var target = Path()
                target.move(to: locate(along: 0, offline: 0))
                target.addLine(to: locate(along: maxAlong, offline: 0))
                context.stroke(target, with: .color(Theme.muted.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                var marker = 50.0
                while marker < maxAlong {
                    let at = locate(along: marker, offline: 0)
                    context.draw(
                        Text("\(Int(marker))").font(.caption2).foregroundColor(Theme.muted),
                        at: CGPoint(x: plot.minX, y: at.y),
                        anchor: .leading
                    )
                    marker += 50
                }
                for shot in shots {
                    let at = locate(along: shot.carry, offline: shot.offline)
                    let dot = Path(ellipseIn: CGRect(x: at.x - 5, y: at.y - 5, width: 10, height: 10))
                    context.fill(dot, with: .color(Theme.lime))
                }
            }
            .frame(height: 180)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text("Landing carry for the shots in this filter. Right of the line is positive.")
                .font(.caption)
                .foregroundStyle(Theme.muted)
        }
    }
}
