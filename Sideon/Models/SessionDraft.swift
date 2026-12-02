import Foundation
import GolfLaunchCore

struct SessionDraft: Hashable {
    var club: Club
    var temperatureC: Double
    var altitudeMetres: Double
    var relativeHumidity: Double
    var windMph: Double
    var firmness: FairwayFirmness
    var cameraDistanceMetres: Double
    var flightDirection: FlightDirection
    var cameraSide: CameraSide
    var cameraPlacement: CameraPlacement

    var environment: Environment {
        Environment(
            temperatureC: temperatureC,
            altitudeMetres: altitudeMetres,
            relativeHumidity: min(max(relativeHumidity, 0), 1),
            windAlongTargetMps: Units.metresPerSecond(mph: windMph),
            firmness: firmness
        )
    }
}

enum Route: Hashable {
    case setup
    case capture(SessionDraft)
    case video(SessionDraft)
    case modelCheck
    case settings
    case trackman
    case shot(UUID)
}

enum ShotSource: String {
    case live
    case video

    var label: String {
        switch self {
        case .live: return "Camera"
        case .video: return "Video"
        }
    }
}

enum AnalysisMessages {
    static func text(for error: AnalysisError) -> String {
        switch error {
        case .ballNotFound:
            return "The ball wasn't a clear circle. Tap it, or mark the diameter yourself, and keep it brighter than the mat."
        case .noImpact:
            return "The ball never left its rest position in this clip. Arm the camera, then swing, or scrub a video to the frames just before impact."
        case .tooFewFrames:
            return "The ball left the picture too quickly to fit a launch. Step the phone back a little so the first flight stays in frame, or try 120 fps if 240 only catches a frame or two."
        case .fitFailed:
            return "The track was too messy to fit a straight launch. A still tripod and a plain background help."
        case .unrealistic:
            return "That speed isn't believable. Check the ball size in the picture, and the frame rate on an imported video."
        }
    }
}
