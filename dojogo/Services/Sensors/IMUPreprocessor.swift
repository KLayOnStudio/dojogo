// IMUPreprocessor.swift
// DojoGo - Shared preprocessing from decoded sensor samples to canonical IMUSamples
//
// Steps (docs/SHINAI_SENSOR_PLAN.md §3–4):
//   1. Clock: map the sensor's µs clock onto the phone's Unix clock. The smallest
//      (arrival − sensor time) seen is the least-delayed packet, so it's taken at
//      once; otherwise the offset creeps up slowly to follow crystal drift.
//      Spacing inside a packet keeps the sensor's own timing.
//   2. Mount: fixed rotation from the sensor frame to the shinai frame (identity for now).
//   3. Orientation + gravity: 6-axis Madgwick filter for sensors without fusion.
//      The accelerometer only corrects tilt when it reads close to 1 g, so the
//      big forces of a swing don't drag the estimate around.
//   4. Output IMUSample: ax/ay/az = gravity removed, raw_* = gravity included.

import Foundation
import simd

final class IMUPreprocessor {
    /// Sensor frame → shinai frame. Set once the mounting position is fixed.
    var mountRotation = matrix_identity_double3x3

    private var clockOffsetNs: Double?
    private var lastDeviceUs: UInt64?
    private var q = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    private var hasOrientation = false
    private var seq: Int64 = 0

    private static let gravity = 9.80665
    private static let driftRate = 1e-4           // offset creep per packet toward later arrivals
    private static let beta = 0.08                // Madgwick correction gain
    private static let trustAccelWithin = 0.2     // |a| within ±20% of 1 g → use it for tilt

    func reset() {
        clockOffsetNs = nil
        lastDeviceUs = nil
        hasOrientation = false
        q = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
        seq = 0
    }

    /// `arrivalNs`: phone Unix time (ns) when the packet carrying `samples` arrived.
    func process(_ samples: [DecodedSample], arrivalNs: Int64) -> [IMUSample] {
        guard let newest = samples.last else { return [] }

        // 1. Clock mapping, anchored on the packet's newest sample
        let candidate = Double(arrivalNs) - Double(newest.deviceTimeUs) * 1000
        if let offset = clockOffsetNs, candidate >= offset {
            clockOffsetNs = offset + (candidate - offset) * Self.driftRate
        } else {
            clockOffsetNs = candidate
        }
        let offset = clockOffsetNs ?? candidate

        return samples.map { s in
            // 2. Mount rotation
            let gyro = mountRotation * s.gyro
            let accel = mountRotation * s.accel

            // 3. Orientation and gravity
            let dt = lastDeviceUs.map { min(0.05, max(0, Double(s.deviceTimeUs &- $0) / 1e6)) } ?? 0
            lastDeviceUs = s.deviceTimeUs
            updateOrientation(gyro: gyro, accel: accel, dt: dt)
            let gravityDir = q.inverse.act(SIMD3(0, 0, 1))   // world up, seen from the sensor
            let linear = accel - gravityDir * Self.gravity

            seq += 1
            return IMUSample(
                ts_ns: Int64(Double(s.deviceTimeUs) * 1000 + offset),
                ax: Float(linear.x), ay: Float(linear.y), az: Float(linear.z),
                gx: Float(gyro.x), gy: Float(gyro.y), gz: Float(gyro.z),
                mx: nil, my: nil, mz: nil,
                qw: Float(q.real), qx: Float(q.imag.x), qy: Float(q.imag.y), qz: Float(q.imag.z),
                raw_ax: Float(accel.x), raw_ay: Float(accel.y), raw_az: Float(accel.z),
                seq: seq
            )
        }
    }

    // MARK: - Madgwick (6-axis), q = sensor → world

    private func updateOrientation(gyro: SIMD3<Double>, accel: SIMD3<Double>, dt: Double) {
        let aNorm = simd_length(accel)
        if !hasOrientation {
            // Start level with gravity so there's no settling period
            guard aNorm > 0 else { return }
            q = simd_quatd(from: simd_normalize(accel), to: SIMD3(0, 0, 1))
            hasOrientation = true
            return
        }
        guard dt > 0 else { return }

        var qw = q.real, qx = q.imag.x, qy = q.imag.y, qz = q.imag.z
        let (gx, gy, gz) = (gyro.x, gyro.y, gyro.z)

        // Rate of change from the gyro
        var dw = 0.5 * (-qx * gx - qy * gy - qz * gz)
        var dx = 0.5 * (qw * gx + qy * gz - qz * gy)
        var dy = 0.5 * (qw * gy - qx * gz + qz * gx)
        var dz = 0.5 * (qw * gz + qx * gy - qy * gx)

        // Gradient-descent tilt correction, only when the accelerometer reads ~1 g
        if abs(aNorm / Self.gravity - 1) < Self.trustAccelWithin {
            let a = accel / aNorm
            let f1 = 2 * (qx * qz - qw * qy) - a.x
            let f2 = 2 * (qw * qx + qy * qz) - a.y
            let f3 = 2 * (0.5 - qx * qx - qy * qy) - a.z
            var sw = -2 * qy * f1 + 2 * qx * f2
            var sx = 2 * qz * f1 + 2 * qw * f2 - 4 * qx * f3
            var sy = -2 * qw * f1 + 2 * qz * f2 - 4 * qy * f3
            var sz = 2 * qx * f1 + 2 * qy * f2
            let n = (sw * sw + sx * sx + sy * sy + sz * sz).squareRoot()
            if n > 0 {
                sw /= n; sx /= n; sy /= n; sz /= n
                dw -= Self.beta * sw; dx -= Self.beta * sx
                dy -= Self.beta * sy; dz -= Self.beta * sz
            }
        }

        qw += dw * dt; qx += dx * dt; qy += dy * dt; qz += dz * dt
        q = simd_normalize(simd_quatd(ix: qx, iy: qy, iz: qz, r: qw))
    }
}
