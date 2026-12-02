import Foundation

/// Where the phone is aimed. Side-on is the tracking setup.
/// Face-on is for watching the clubface close. It is not the measurement geometry.
public enum CameraPlacement: String, Codable, CaseIterable, Hashable, Sendable {
    case sideOn
    case faceOn

    public var label: String {
        switch self {
        case .sideOn: return "Side-on"
        case .faceOn: return "Face-on"
        }
    }

    public var guidance: String {
        switch self {
        case .sideOn:
            return "Side-on, down the target line, is the setup the ball tracker is built for. Speed and launch come from this view."
        case .faceOn:
            return "Face-on, or from behind the ball, shows the clubface closing. A straight pull is the face shutting through impact. Ball speed and launch from this angle are less trustworthy."
        }
    }

    public var isTrackingSetup: Bool { self == .sideOn }
}

public struct ImpactSlice: Equatable, Sendable {
    /// Indices into the original timestamp array.
    public var indices: [Int]
    /// Index within `indices` of the frame closest to impact.
    public var impactIndex: Int

    public init(indices: [Int], impactIndex: Int) {
        self.indices = indices
        self.impactIndex = impactIndex
    }
}

/// Picks the frames to keep around the detected launch.
public enum ImpactWindow {
    public static func slice(
        times: [Double],
        impact: Double,
        before: Double = 0.5,
        after: Double = 0.5
    ) -> ImpactSlice? {
        let hits = times.enumerated().compactMap { index, time -> Int? in
            (time >= impact - before && time <= impact + after) ? index : nil
        }
        guard let first = hits.first else { return nil }
        var best = first
        var bestGap = abs(times[first] - impact)
        for index in hits.dropFirst() {
            let gap = abs(times[index] - impact)
            if gap < bestGap {
                best = index
                bestGap = gap
            }
        }
        let local = hits.firstIndex(of: best) ?? 0
        return ImpactSlice(indices: hits, impactIndex: local)
    }
}
