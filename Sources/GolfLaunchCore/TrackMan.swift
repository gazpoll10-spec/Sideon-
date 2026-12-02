import Foundation

public struct TrackManShot: Equatable, Sendable {
    public var club: Club?
    public var clubName: String
    public var ballSpeedMph: Double?
    public var clubSpeedMph: Double?
    public var launchDeg: Double?
    public var directionDeg: Double?
    public var spinRpm: Double?
    public var spinAxisDeg: Double?
    public var carryYards: Double?
    public var totalYards: Double?
    public var offlineYards: Double?

    public init(
        club: Club?,
        clubName: String,
        ballSpeedMph: Double? = nil,
        clubSpeedMph: Double? = nil,
        launchDeg: Double? = nil,
        directionDeg: Double? = nil,
        spinRpm: Double? = nil,
        spinAxisDeg: Double? = nil,
        carryYards: Double? = nil,
        totalYards: Double? = nil,
        offlineYards: Double? = nil
    ) {
        self.club = club
        self.clubName = clubName
        self.ballSpeedMph = ballSpeedMph
        self.clubSpeedMph = clubSpeedMph
        self.launchDeg = launchDeg
        self.directionDeg = directionDeg
        self.spinRpm = spinRpm
        self.spinAxisDeg = spinAxisDeg
        self.carryYards = carryYards
        self.totalYards = totalYards
        self.offlineYards = offlineYards
    }
}

public struct ShotPair: Equatable, Sendable {
    public var sideon: ComparedShot
    public var trackman: TrackManShot

    public init(sideon: ComparedShot, trackman: TrackManShot) {
        self.sideon = sideon
        self.trackman = trackman
    }
}

public struct MetricError: Equatable, Sendable {
    public var name: String
    /// Mean of Sideon minus TrackMan. Positive means Sideon reads high.
    public var bias: Double
    public var rms: Double
    public var count: Int

    public init(name: String, bias: Double, rms: Double, count: Int) {
        self.name = name
        self.bias = bias
        self.rms = rms
        self.count = count
    }
}

public enum ShotComparison {
    /// `offset` skips TrackMan rows when positive, and Sideon rows when negative.
    /// Both lists must already be in session order, oldest first.
    public static func pairs(sideon: [ComparedShot], trackman: [TrackManShot], offset: Int) -> [ShotPair] {
        var side = sideon
        var reference = trackman
        if offset > 0 {
            reference.removeFirst(min(offset, reference.count))
        } else if offset < 0 {
            side.removeFirst(min(-offset, side.count))
        }
        return zip(side, reference).map { ShotPair(sideon: $0, trackman: $1) }
    }

    public static func errors(_ pairs: [ShotPair]) -> [MetricError] {
        var rows: [MetricError] = []
        func add(_ name: String, _ diffs: [Double]) {
            guard !diffs.isEmpty else { return }
            let bias = diffs.reduce(0, +) / Double(diffs.count)
            let rms = (diffs.reduce(0) { $0 + $1 * $1 } / Double(diffs.count)).squareRoot()
            rows.append(MetricError(name: name, bias: bias, rms: rms, count: diffs.count))
        }
        add("Ball speed", pairs.compactMap { pair in
            pair.trackman.ballSpeedMph.map { pair.sideon.ballSpeedMph - $0 }
        })
        add("Launch", pairs.compactMap { pair in
            pair.trackman.launchDeg.map { pair.sideon.launchDeg - $0 }
        })
        add("Direction", pairs.compactMap { pair in
            guard let side = pair.sideon.directionDeg, let reference = pair.trackman.directionDeg else { return nil }
            return side - reference
        })
        add("Spin", pairs.compactMap { pair in
            pair.trackman.spinRpm.map { pair.sideon.spinRpm - $0 }
        })
        add("Carry", pairs.compactMap { pair in
            pair.trackman.carryYards.map { pair.sideon.carryYards - $0 }
        })
        add("Total", pairs.compactMap { pair in
            pair.trackman.totalYards.map { pair.sideon.totalYards - $0 }
        })
        add("Offline", pairs.compactMap { pair in
            pair.trackman.offlineYards.map { pair.sideon.offlineYards - $0 }
        })
        return rows
    }

    /// One smoothed correction per club, folded in session order.
    public static func suggestedCorrections(_ pairs: [ShotPair]) -> [Club: ClubCorrection] {
        var byClub: [Club: ClubCorrection] = [:]
        for pair in pairs {
            let club = pair.trackman.club ?? pair.sideon.club
            let previous = byClub[club] ?? .identity
            byClub[club] = CorrectionFit.incorporate(
                previous: previous,
                predictedBallSpeed: pair.sideon.ballSpeedMph,
                predictedLaunchDeg: pair.sideon.launchDeg,
                predictedCarry: pair.sideon.carryYards,
                referenceBallSpeed: pair.trackman.ballSpeedMph,
                referenceLaunchDeg: pair.trackman.launchDeg,
                referenceCarry: pair.trackman.carryYards
            )
        }
        return byClub
    }
}

public enum ClubName {
    public static func parse(_ text: String) -> Club? {
        let key = text.lowercased().filter { $0.isLetter || $0.isNumber }
        switch key {
        case "driver", "dr", "1w": return .driver
        case "3wood", "3w": return .wood3
        case "5wood", "5w": return .wood5
        case "3hybrid", "3h": return .hybrid3
        case "4hybrid", "4h": return .hybrid4
        case "3iron", "3i": return .iron3
        case "4iron", "4i": return .iron4
        case "5iron", "5i": return .iron5
        case "6iron", "6i": return .iron6
        case "7iron", "7i": return .iron7
        case "8iron", "8i": return .iron8
        case "9iron", "9i": return .iron9
        case "pitchingwedge", "pw": return .pitchingWedge
        case "gapwedge", "gw", "approachwedge", "aw": return .gapWedge
        case "sandwedge", "sw": return .sandWedge
        case "lobwedge", "lw": return .lobWedge
        default: return nil
        }
    }
}

public struct TrackManParse: Equatable, Sendable {
    public var shots: [TrackManShot]
    public var warnings: [String]

    public init(shots: [TrackManShot], warnings: [String]) {
        self.shots = shots
        self.warnings = warnings
    }
}

public enum TrackManCSV {
    public static func parse(_ text: String) -> TrackManParse {
        let table = CSVTable.parse(text)
        guard let header = table.first else {
            return TrackManParse(shots: [], warnings: ["The file has no header row."])
        }
        let columns = Columns(header: header)
        guard columns.carry != nil || columns.ballSpeed != nil else {
            return TrackManParse(shots: [], warnings: ["No carry or ball-speed column was recognised."])
        }
        var shots: [TrackManShot] = []
        var warnings: [String] = []
        if columns.speedIsKilometresPerHour {
            warnings.append("Speeds were read as km/h and converted to mph.")
        }
        if columns.distanceIsMetres {
            warnings.append("Distances were read as metres and converted to yards.")
        }
        for row in table.dropFirst() {
            if row.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            let clubText = columns.club.flatMap { value($0, row) } ?? ""
            shots.append(TrackManShot(
                club: ClubName.parse(clubText),
                clubName: clubText.isEmpty ? "Shot" : clubText,
                ballSpeedMph: columns.ballSpeed.flatMap { number($0, row).map { columns.speed($0) } },
                clubSpeedMph: columns.clubSpeed.flatMap { number($0, row).map { columns.speed($0) } },
                launchDeg: columns.launch.flatMap { number($0, row) },
                directionDeg: columns.direction.flatMap { number($0, row) },
                spinRpm: columns.spin.flatMap { number($0, row) },
                spinAxisDeg: columns.axis.flatMap { number($0, row) },
                carryYards: columns.carry.flatMap { number($0, row).map { columns.distance($0) } },
                totalYards: columns.total.flatMap { number($0, row).map { columns.distance($0) } },
                offlineYards: columns.side.flatMap { number($0, row).map { columns.distance($0) } }
            ))
        }
        return TrackManParse(shots: shots, warnings: warnings)
    }

    private static func value(_ index: Int, _ row: [String]) -> String? {
        guard index < row.count else { return nil }
        let text = row[index].trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func number(_ index: Int, _ row: [String]) -> Double? {
        guard let text = value(index, row) else { return nil }
        return Double(text.replacingOccurrences(of: ",", with: ""))
    }

    struct Columns {
        var club: Int?
        var clubSpeed: Int?
        var ballSpeed: Int?
        var launch: Int?
        var direction: Int?
        var spin: Int?
        var axis: Int?
        var carry: Int?
        var total: Int?
        var side: Int?
        var speedIsKilometresPerHour = false
        var speedIsMetresPerSecond = false
        var distanceIsMetres = false

        init(header: [String]) {
            for (index, raw) in header.enumerated() {
                let name = raw.lowercased()
                let key = name.filter { $0.isLetter }
                if key.contains("kmh") || name.contains("km/h") { speedIsKilometresPerHour = true }
                if name.contains("m/s") { speedIsMetresPerSecond = true }
                if key == "m" || name.contains("(m)") || name.contains("metres") || name.contains("meters") {
                    distanceIsMetres = true
                }
                if key.contains("spinaxis") || key == "axis" {
                    axis = index
                } else if key.contains("clubspeed") || key.contains("clubheadspeed") {
                    clubSpeed = index
                } else if key.contains("ballspeed") {
                    ballSpeed = index
                } else if key.contains("launchdirection") || key.contains("sideangle") || key.contains("horizontallaunch") || key == "direction" || key == "hla" {
                    direction = index
                } else if key.contains("launchangle") || key.contains("verticallaunch") || key == "launch" || key == "vla" {
                    launch = index
                } else if key.contains("spinrate") || key == "spin" || key.contains("backspin") {
                    spin = index
                } else if key == "carry" || key.hasPrefix("carry") {
                    carry = index
                } else if key == "total" || key.hasPrefix("total") {
                    total = index
                } else if key == "side" || key.hasPrefix("side") || key.contains("offline") {
                    side = index
                } else if key == "club" || key.contains("clubname") || key.contains("clubtype") {
                    club = index
                }
            }
        }

        func speed(_ value: Double) -> Double {
            if speedIsMetresPerSecond { return value * 2.2369362920544 }
            if speedIsKilometresPerHour { return value * 0.62137119223733 }
            return value
        }

        func distance(_ value: Double) -> Double {
            distanceIsMetres ? value * 1.0936132983377 : value
        }
    }
}

enum CSVTable {
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let characters = Array(text)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if inQuotes {
                if character == "\"" {
                    if index + 1 < characters.count && characters[index + 1] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
            } else if character == "\"" {
                inQuotes = true
            } else if character == "," {
                row.append(field)
                field = ""
            } else if character == "\n" {
                row.append(field)
                rows.append(row)
                row = []
                field = ""
            } else if character != "\r" {
                field.append(character)
            }
            index += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }
}
