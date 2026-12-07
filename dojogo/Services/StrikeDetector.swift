// StrikeDetector.swift
// DojoGo - Real-time strike (tenouchi stop) detection
//
// Runs per IMU sample (100 Hz). A strike is the abrupt stop at the end of a cut:
// angular velocity builds to a high peak, then collapses within a fraction of a
// second as the grip squeezes (tenouchi). The shinai often bounces back slightly,
// which shows up as the rotation reversing along the swing axis.
//
//   idle ──ω > startOmega──▶ swinging ──ω ≤ stopRatio·peak within maxStopSec──▶ STRIKE
//                               │
//                               └── slow decay / too long ──▶ idle (no strike)
//
// Bounce is measured after the strike for logging only; the strike fires at
// the stop so the visual lands on the cut, not after it.
//
// Straightness (forest log stage): while a swing is in progress, the gyro is
// turned into the world frame with the sample's attitude (z = up) and added to a
// 3×3 sum of ω·ωᵀ. At the strike its main axis gives
//   tilt  — the axis's angle from horizontal (a diagonal cut), and
//   twist — the share of rotation not about that axis (blade twist / wobble).
// A straight men swing turns about one horizontal axis. Tested on phone-only
// swings (tools/sensor_analysis/straightness.py): straight ≤2°/≤3%, diagonal
// 11–15°, twisted 11–33% twist.

import Foundation
import simd

final class StrikeDetector {

    struct Config {
        var startOmega: Float = 4.0        // rad/s — rotation that counts as a swing in progress
        var minPeakOmega: Float = 6.0      // rad/s — swing must reach this to be a cut
        var stopRatio: Float = 0.4         // stop when ω falls to this fraction of the peak…
        var maxStopSec: Double = 0.12      // …within this long after the peak
        var maxSwingSec: Double = 1.5      // give up on a "swing" that never stops
        var cooldownSec: Double = 0.4      // ignore follow-through after a strike
        var bounceWindowSec: Double = 0.15 // look for reversal this long after the strike
        var bounceOmega: Float = 1.0       // rad/s reversal along the swing axis = bounce
    }

    struct Strike {
        let peakOmega: Float
        let stopMs: Double         // peak → stop
        let peakAccel: Float       // m/s², max user acceleration during the swing
        var tiltDeg: Float = 0     // swing axis vs horizontal
        var twistPct: Float = 0    // rotation off the main axis
        /// Which way the cut leaned, seen by the player: > 0 = from upper LEFT to lower
        /// right, < 0 = from upper RIGHT to lower left (magnitude = tiltDeg). Uses the
        /// phone's own left–right (x) axis, which faces the player when mounted.
        var tiltSignedDeg: Float = 0

        /// Lenient thresholds for a casual game (straight swings tested at ≤2° / ≤3%).
        static let maxStraightTilt: Float = 7
        static let maxStraightTwist: Float = 8
        var isStraight: Bool { tiltDeg < Self.maxStraightTilt && twistPct < Self.maxStraightTwist }
    }

    /// Running ω·ωᵀ (world frame) over the current swing, for straightness.
    private var axisSum = simd_float3x3()
    /// The device's x axis (its left–right) in the world frame, at the latest sample.
    private var deviceRight = SIMD3<Float>(1, 0, 0)

    private func addToAxisSum(_ s: IMUSample, gyro: SIMD3<Float>) {
        let q = simd_quatf(ix: s.qx, iy: s.qy, iz: s.qz, r: s.qw)
        let hasAttitude = simd_length(q.vector) > 0.5
        let w = hasAttitude ? q.act(gyro) : gyro
        if hasAttitude { deviceRight = q.act(SIMD3<Float>(1, 0, 0)) }
        axisSum += simd_float3x3(columns: (w * w.x, w * w.y, w * w.z))
    }

    /// Tilt (°) and twist (%) of the swing so far: the main axis of axisSum by power iteration.
    private func straightness() -> (tilt: Float, twist: Float, signed: Float) {
        let m = axisSum
        let trace = m[0][0] + m[1][1] + m[2][2]
        guard trace > 0 else { return (0, 0, 0) }
        var v = simd_normalize(SIMD3<Float>(1, 0.5, 0.25))
        for _ in 0..<30 {
            let n = m * v
            let len = simd_length(n)
            guard len > 0 else { break }
            v = n / len
        }
        let lambda = simd_dot(v, m * v)
        let tilt = asin(min(1, abs(v.z))) * 180 / .pi
        // Point the axis to the player's right; then its right end raised (z > 0) means
        // the blade came down from the upper left toward the lower right.
        if simd_dot(v, deviceRight) < 0 { v = -v }
        let signed = asin(max(-1, min(1, v.z))) * 180 / .pi
        return (tilt, 100 * max(0, 1 - lambda / trace), signed)
    }

    private enum State {
        case idle
        case swinging(start: Double, peak: Float, peakAt: Double, axis: SIMD3<Float>, peakAccel: Float)
        case cooldown(until: Double, axis: SIMD3<Float>, strikeAt: Double, bounce: Float?)   // nil once logged
    }

    private let config: Config
    private var state: State = .idle

    /// Called on the main thread when a strike is detected.
    var onStrike: ((Strike) -> Void)?

    init(config: Config = Config()) {
        self.config = config
    }

    func reset() {
        state = .idle
    }

    func process(_ s: IMUSample) {
        let t = Double(s.ts_ns) / 1_000_000_000
        let gyro = SIMD3<Float>(s.gx, s.gy, s.gz)
        let omega = simd_length(gyro)
        let accel = simd_length(SIMD3<Float>(s.ax, s.ay, s.az))

        switch state {
        case .idle:
            if omega > config.startOmega {
                axisSum = simd_float3x3()
                addToAxisSum(s, gyro: gyro)
                state = .swinging(start: t, peak: omega, peakAt: t,
                                  axis: simd_normalize(gyro), peakAccel: accel)
            }

        case .swinging(let start, var peak, var peakAt, var axis, var peakAccel):
            peakAccel = max(peakAccel, accel)
            addToAxisSum(s, gyro: gyro)
            if omega > peak {
                peak = omega
                peakAt = t
                axis = simd_normalize(gyro)
            }

            let sincePeak = t - peakAt
            if omega <= config.stopRatio * peak {
                if peak >= config.minPeakOmega && sincePeak <= config.maxStopSec {
                    let st = straightness()
                    let strike = Strike(peakOmega: peak, stopMs: sincePeak * 1000, peakAccel: peakAccel,
                                        tiltDeg: st.tilt, twistPct: st.twist, tiltSignedDeg: st.signed)
                    print(String(format: "🥢 STRIKE  peak %.1f rad/s  stop %.0f ms  accel %.1f m/s²  tilt %+.1f°  twist %.1f%% %@",
                                 strike.peakOmega, strike.stopMs, strike.peakAccel, strike.tiltSignedDeg, strike.twistPct,
                                 strike.isStraight ? "STRAIGHT" : ""))
                    state = .cooldown(until: t + config.cooldownSec, axis: axis, strikeAt: t, bounce: 0)
                    onStrike?(strike)
                } else {
                    if peak >= config.minPeakOmega {
                        print(String(format: "🥢 slow stop  peak %.1f rad/s  stop %.0f ms (max %.0f)",
                                     peak, sincePeak * 1000, config.maxStopSec * 1000))
                    }
                    state = .idle
                }
            } else if t - start > config.maxSwingSec {
                state = .idle
            } else {
                state = .swinging(start: start, peak: peak, peakAt: peakAt, axis: axis, peakAccel: peakAccel)
            }

        case .cooldown(let until, let axis, let strikeAt, var bounce):
            if let b = bounce {
                if t - strikeAt <= config.bounceWindowSec {
                    // Rotation against the swing axis = the shinai springing back
                    bounce = max(b, -simd_dot(gyro, axis))
                } else {
                    print(String(format: "🥢   bounce %.1f rad/s %@", b,
                                 b >= config.bounceOmega ? "✓" : "(none)"))
                    bounce = nil
                }
            }
            state = t >= until ? .idle
                : .cooldown(until: until, axis: axis, strikeAt: strikeAt, bounce: bounce)
        }
    }
}
