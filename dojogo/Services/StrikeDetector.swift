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
                state = .swinging(start: t, peak: omega, peakAt: t,
                                  axis: simd_normalize(gyro), peakAccel: accel)
            }

        case .swinging(let start, var peak, var peakAt, var axis, var peakAccel):
            peakAccel = max(peakAccel, accel)
            if omega > peak {
                peak = omega
                peakAt = t
                axis = simd_normalize(gyro)
            }

            let sincePeak = t - peakAt
            if omega <= config.stopRatio * peak {
                if peak >= config.minPeakOmega && sincePeak <= config.maxStopSec {
                    let strike = Strike(peakOmega: peak, stopMs: sincePeak * 1000, peakAccel: peakAccel)
                    print(String(format: "🥢 STRIKE  peak %.1f rad/s  stop %.0f ms  accel %.1f m/s²",
                                 strike.peakOmega, strike.stopMs, strike.peakAccel))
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
