import Foundation

/// How much the ball is assumed to roll after landing. This is a fairway model, not a measurement.
public enum FairwayFirmness: String, Codable, CaseIterable, Hashable, Sendable {
    case soft
    case normal
    case firm

    public var label: String {
        switch self {
        case .soft: return "Soft"
        case .normal: return "Normal"
        case .firm: return "Firm"
        }
    }

    var rollScale: Double {
        switch self {
        case .soft: return 0.65
        case .normal: return 1.0
        case .firm: return 1.35
        }
    }
}

/// Air and ground conditions for the flight model.
public struct Environment: Codable, Hashable, Sendable, Equatable {
    public var temperatureC: Double
    public var altitudeMetres: Double
    /// 0 is dry air, 1 is saturated. Moist air is slightly less dense.
    public var relativeHumidity: Double
    /// Along the target line. Positive is a tailwind (it helps the shot), in metres per second.
    public var windAlongTargetMps: Double
    public var firmness: FairwayFirmness

    public init(
        temperatureC: Double,
        altitudeMetres: Double,
        relativeHumidity: Double,
        windAlongTargetMps: Double,
        firmness: FairwayFirmness
    ) {
        self.temperatureC = temperatureC
        self.altitudeMetres = altitudeMetres
        self.relativeHumidity = relativeHumidity
        self.windAlongTargetMps = windAlongTargetMps
        self.firmness = firmness
    }

    /// 20°C, sea level, 50% humidity, still air, normal fairway.
    /// The published driver check (167 mph, 10.9°, 2700 rpm) is defined here.
    public static let reference = Environment(
        temperatureC: 20,
        altitudeMetres: 0,
        relativeHumidity: 0.5,
        windAlongTargetMps: 0,
        firmness: .normal
    )

    public var airDensity: Double {
        AirDensity.kilogramsPerCubicMetre(
            temperatureC: temperatureC,
            altitudeMetres: altitudeMetres,
            relativeHumidity: relativeHumidity
        )
    }
}

public enum AirDensity {
    /// Ideal-gas density from station pressure (barometric, lapse 8434.5 m) and
    /// a Magnus vapour term. Humidity lowers density because water vapour is lighter than dry air.
    public static func kilogramsPerCubicMetre(
        temperatureC: Double,
        altitudeMetres: Double,
        relativeHumidity: Double
    ) -> Double {
        let temperatureK = temperatureC + 273.15
        guard temperatureK > 1 else { return 1.2 }
        let pressure = 101_325.0 * exp(-altitudeMetres / 8434.5)
        let saturation = 610.94 * exp(17.625 * temperatureC / (temperatureC + 243.04))
        let humidity = min(max(relativeHumidity, 0), 1)
        let vapour = min(humidity * saturation, pressure * 0.99)
        let dry = pressure - vapour
        let dryGas = 287.058
        let vapourGas = 461.495
        return dry / (dryGas * temperatureK) + vapour / (vapourGas * temperatureK)
    }
}
