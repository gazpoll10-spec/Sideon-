import GolfLaunchCore
import SwiftData
import SwiftUI

struct HomeView: View {
    @Query(sort: \ShotRecord.createdAt, order: .reverse) private var shots: [ShotRecord]
    @SwiftUI.Environment(\.modelContext) private var modelContext
    @State private var path = NavigationPath()
    @State private var clubFilter = "all"
    @AppStorage("sideon.normalise") private var normalise = false
    @AppStorage("sideon.useCalibration") private var useCalibration = true
    @AppStorage("sideon.ballType") private var ballRaw = BallType.premium.rawValue
    @AppStorage("sideon.correctionRevision") private var correctionRevision = 0
    @ObservedObject private var screenshots = ScreenshotDirector.shared

    var body: some View {
        NavigationStack(path: $path) {
            ZStack(alignment: .bottom) {
                Theme.background.ignoresSafeArea()
                ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        header
                        if shots.isEmpty {
                            emptyState
                        } else {
                            if let latest = shots.first {
                                latestCard(latest)
                            }
                            filters
                            normaliseRow
                            averages
                            shotList
                            DispersionPlot(shots: filtered.map { shot in
                                let figures = figures(for: shot)
                                return (carry: figures.carryYards, offline: figures.offlineYards, total: figures.totalYards)
                            })
                            .id("dispersion")
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 120)
                }
                .task(id: screenshots.anchor) {
                    guard screenshots.anchor == "dispersion" else { return }
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    proxy.scrollTo("dispersion", anchor: .top)
                }
                }
                VStack(spacing: 10) {
                    PrimaryButton(title: "Measure a shot", systemImage: "camera") {
                        path.append(Route.setup)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
                .background(
                    LinearGradient(
                        colors: [Theme.background.opacity(0), Theme.background],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea()
                    .frame(height: 120)
                    .allowsHitTesting(false)
                )
            }
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                screenshots.attach(path: $path, clubFilter: $clubFilter)
                screenshots.startIfNeeded(context: modelContext)
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .setup:
                    SetupView { draft, kind in
                        switch kind {
                        case .camera:
                            path.append(Route.capture(draft))
                        case .video:
                            path.append(Route.video(draft))
                        }
                    }
                case .capture(let draft):
                    CaptureView(draft: draft) { shot, fps, log, clip in
                        openSaved(shot, source: .live, frameRate: fps, draft: draft, log: log, clip: clip)
                    }
                case .video(let draft):
                    VideoImportView(draft: draft) { shot, fps, log, clip in
                        openSaved(shot, source: .video, frameRate: fps, draft: draft, log: log, clip: clip)
                    }
                case .modelCheck:
                    ModelCheckView()
                case .settings:
                    SettingsView()
                case .trackman:
                    TrackManCompareView()
                case .shot(let id):
                    ShotDetailView(id: id)
                }
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Sideon")
                    .font(Theme.display(34))
                    .foregroundStyle(Theme.ink)
                Text("Side-on launch monitor")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
            Button {
                path.append(Route.settings)
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .background(Theme.surface, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Settings")
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 16) {
            PlacementDiagram()
            Text("No shots yet. Set the phone side-on, about two and a half metres from the ball, and Sideon turns the first moments after impact into a speed, a launch angle and a carry.")
                .font(.body)
                .foregroundStyle(Theme.ink.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
            Button("Check the flight model") {
                path.append(Route.modelCheck)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.lime)
        }
    }

    private func latestCard(_ shot: ShotRecord) -> some View {
        Button {
            path.append(Route.shot(shot.id))
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(shot.club.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.lime)
                    if figures(for: shot).normalised { NormalisedBadge() }
                    Spacer()
                    Text(shot.createdAt, format: .dateTime.day().month(.abbreviated).hour().minute())
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
                HStack(alignment: .lastTextBaseline, spacing: 8) {
                    Text(Format.yards(figures(for: shot).carryYards))
                        .font(Theme.display(64))
                        .foregroundStyle(Theme.ink)
                    Text("yd carry")
                        .font(.title3)
                        .foregroundStyle(Theme.muted)
                }
                HStack(spacing: 16) {
                    labeled("Ball", Format.speed(shot.ballSpeedMph) + " mph")
                    labeled("Launch", Format.degrees(shot.verticalLaunchDeg))
                    labeled("Fit", Format.percent(shot.measurementConfidence))
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.7)
                .foregroundStyle(Theme.muted)
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.ink)
        }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip("All", id: "all")
                ForEach(clubsInUse, id: \.self) { club in
                    filterChip(club.shortName, id: club.rawValue)
                }
            }
        }
    }

    private func filterChip(_ title: String, id: String) -> some View {
        Button {
            clubFilter = id
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(clubFilter == id ? Theme.ink : Theme.surface, in: Capsule())
                .foregroundStyle(clubFilter == id ? Theme.background : Theme.ink)
        }
        .buttonStyle(.plain)
    }

    private var averages: some View {
        let rows = filtered
        return VStack(alignment: .leading, spacing: 8) {
            Eyebrow(text: rows.isEmpty ? "No shots in this filter" : "Average of \(rows.count)")
            if !rows.isEmpty {
                HStack(spacing: 8) {
                    StatTile(label: "Carry", value: Format.yards(mean(rows.map { figures(for: $0).carryYards })) + " yd")
                    StatTile(label: "Speed", value: Format.speed(mean(rows.map(\.ballSpeedMph))))
                    StatTile(label: "Launch", value: Format.degrees(mean(rows.map(\.verticalLaunchDeg))))
                }
            }
        }
    }

    private var shotList: some View {
        VStack(spacing: 8) {
            ForEach(filtered) { shot in
                Button {
                    path.append(Route.shot(shot.id))
                } label: {
                    HStack {
                        Text(shot.club.shortName)
                            .font(.system(size: 13, weight: .bold))
                            .frame(width: 36)
                            .foregroundStyle(Theme.lime)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(Format.yards(figures(for: shot).carryYards)) yd")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                            Text("\(Format.speed(shot.ballSpeedMph)) mph · \(Format.degrees(shot.verticalLaunchDeg))")
                                .font(.caption)
                                .foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Text(shot.source.label)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.muted)
                    }
                    .padding(12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Delete", role: .destructive) {
                        modelContext.delete(shot)
                    }
                }
            }
        }
    }

    private var filtered: [ShotRecord] {
        if clubFilter == "all" { return Array(shots) }
        return shots.filter { $0.clubRaw == clubFilter }
    }

    private var clubsInUse: [Club] {
        let raw = Set(shots.map(\.clubRaw))
        return Club.allCases.filter { raw.contains($0.rawValue) }
    }

    private func mean(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    private var normaliseRow: some View {
        HStack {
            Toggle("Normalise", isOn: $normalise)
                .tint(Theme.lime)
                .font(.subheadline)
            if normalise { NormalisedBadge() }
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

    private func openSaved(_ shot: MeasuredShot, source: ShotSource, frameRate: Double, draft: SessionDraft, log: ShotLog?, clip: SavedClip?) {
        let record = ShotRecord(shot: shot, source: source, frameRate: frameRate, conditions: draft.environment, log: log)
        record.cameraViewRaw = draft.cameraPlacement.rawValue
        if let clip {
            let name = "\(record.id.uuidString).mp4"
            let destination = ClipLibrary.url(for: name)
            try? FileManager.default.removeItem(at: destination)
            if (try? FileManager.default.moveItem(at: clip.url, to: destination)) != nil
                || (try? FileManager.default.copyItem(at: clip.url, to: destination)) != nil {
                record.clipFileName = name
                record.impactFrameIndex = clip.impactIndex
                record.replayFrameCount = clip.frameCount
                record.impactTimeSeconds = clip.impactTime
            }
            let keep = UserDefaults.standard.integer(forKey: "sideon.clipKeepCount")
            ClipLibrary.prune(keeping: keep == 0 ? 24 : keep)
        }
        modelContext.insert(record)
        try? modelContext.save()
        var next = NavigationPath()
        next.append(Route.shot(record.id))
        path = next
    }
}

enum SetupDestination {
    case camera
    case video
}
