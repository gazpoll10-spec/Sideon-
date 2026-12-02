import Foundation

/// Constant-velocity Kalman filter on image or world position.
/// State is `[x, y, vx, vy]`. Process noise is white acceleration.
public struct KalmanFilter2D: Sendable {
    public private(set) var position: Vec2
    public private(set) var velocity: Vec2
    /// Row-major 4×4 covariance.
    private var covariance: [Double]

    public init(position: Vec2, velocity: Vec2, positionSigma: Double, velocitySigma: Double) {
        self.position = position
        self.velocity = velocity
        let positionVariance = positionSigma * positionSigma
        let velocityVariance = velocitySigma * velocitySigma
        covariance = [
            positionVariance, 0, 0, 0,
            0, positionVariance, 0, 0,
            0, 0, velocityVariance, 0,
            0, 0, 0, velocityVariance
        ]
    }

    public mutating func predict(dt: Double, accelerationSigma: Double) {
        guard dt > 0 else { return }
        let x = position.x + velocity.x * dt
        let y = position.y + velocity.y * dt
        position = Vec2(x, y)

        // P = F P Fᵀ + Q, F = [[I, dt I], [0, I]]
        var next = [Double](repeating: 0, count: 16)
        for row in 0..<4 {
            for col in 0..<4 {
                var value = covariance[row * 4 + col]
                if row < 2 {
                    value += dt * covariance[(row + 2) * 4 + col]
                }
                if col < 2 {
                    value += dt * covariance[row * 4 + (col + 2)]
                    if row < 2 {
                        value += dt * dt * covariance[(row + 2) * 4 + (col + 2)]
                    }
                }
                next[row * 4 + col] = value
            }
        }

        let dt2 = dt * dt
        let dt3 = dt2 * dt
        let dt4 = dt2 * dt2
        let q = accelerationSigma * accelerationSigma
        let qPosition = q * dt4 / 4
        let qCross = q * dt3 / 2
        let qVelocity = q * dt2
        next[0] += qPosition
        next[2] += qCross
        next[5] += qPosition
        next[7] += qCross
        next[8] += qCross
        next[10] += qVelocity
        next[13] += qCross
        next[15] += qVelocity
        covariance = symmetrize(next)
    }

    public mutating func update(measurement: Vec2, measurementSigma: Double) {
        let noise = measurementSigma * measurementSigma
        let s00 = covariance[0] + noise
        let s01 = covariance[1]
        let s10 = covariance[4]
        let s11 = covariance[5]
        let determinant = s00 * s11 - s01 * s10
        guard abs(determinant) > 1e-12 else { return }
        let inv00 = s11 / determinant
        let inv01 = -s01 / determinant
        let inv10 = -s10 / determinant
        let inv11 = s00 / determinant

        // K is 4×2. P Hᵀ is the first two columns of P.
        var gain = [Double](repeating: 0, count: 8)
        for row in 0..<4 {
            let a = covariance[row * 4]
            let b = covariance[row * 4 + 1]
            gain[row * 2] = a * inv00 + b * inv10
            gain[row * 2 + 1] = a * inv01 + b * inv11
        }

        let innovationX = measurement.x - position.x
        let innovationY = measurement.y - position.y
        position.x += gain[0] * innovationX + gain[1] * innovationY
        position.y += gain[2] * innovationX + gain[3] * innovationY
        velocity.x += gain[4] * innovationX + gain[5] * innovationY
        velocity.y += gain[6] * innovationX + gain[7] * innovationY

        // Joseph form: (I − KH) P (I − KH)ᵀ + K R Kᵀ
        var eyeMinusKH = identity4()
        for row in 0..<4 {
            eyeMinusKH[row * 4] -= gain[row * 2]
            eyeMinusKH[row * 4 + 1] -= gain[row * 2 + 1]
        }
        let temp = multiply(eyeMinusKH, covariance)
        var updated = multiply(temp, transpose(eyeMinusKH))
        // K R Kᵀ, R = noise * I₂
        for row in 0..<4 {
            for col in 0..<4 {
                var extra = 0.0
                for k in 0..<2 {
                    extra += gain[row * 2 + k] * noise * gain[col * 2 + k]
                }
                updated[row * 4 + col] += extra
            }
        }
        covariance = symmetrize(updated)
    }

    private func identity4() -> [Double] {
        [
            1, 0, 0, 0,
            0, 1, 0, 0,
            0, 0, 1, 0,
            0, 0, 0, 1
        ]
    }

    private func transpose(_ matrix: [Double]) -> [Double] {
        var result = [Double](repeating: 0, count: 16)
        for row in 0..<4 {
            for col in 0..<4 {
                result[col * 4 + row] = matrix[row * 4 + col]
            }
        }
        return result
    }

    private func multiply(_ left: [Double], _ right: [Double]) -> [Double] {
        var result = [Double](repeating: 0, count: 16)
        for row in 0..<4 {
            for col in 0..<4 {
                var value = 0.0
                for k in 0..<4 {
                    value += left[row * 4 + k] * right[k * 4 + col]
                }
                result[row * 4 + col] = value
            }
        }
        return result
    }

    private func symmetrize(_ matrix: [Double]) -> [Double] {
        var result = matrix
        for row in 0..<4 {
            for col in (row + 1)..<4 {
                let average = 0.5 * (matrix[row * 4 + col] + matrix[col * 4 + row])
                result[row * 4 + col] = average
                result[col * 4 + row] = average
            }
        }
        return result
    }
}
