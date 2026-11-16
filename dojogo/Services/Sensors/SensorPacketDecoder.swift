// SensorPacketDecoder.swift
// DojoGo - Turns BLE sensor packets into timestamped samples in SI units
//
// One decoder per wire format (docs/SHINAI_SENSOR_PLAN.md §5):
//   .dojogoV1  — batched packets with sequence numbers (firmware/dojogo-sensor)
//   .legacy    — the KendoIMU sketch's service. Older builds send one 26-byte
//                sample per packet; firmware/kendoIMU now sends batched v1-layout
//                packets (8 + 14n bytes) on the same service. Told apart by size.
//
// Output is still in the sensor's frame and clock; IMUPreprocessor maps it onto
// the phone clock and estimates orientation/gravity.

import Foundation
import simd

/// One sample as the sensor measured it: sensor clock, SI units, gravity included.
struct DecodedSample {
    let deviceTimeUs: UInt64     // unwrapped sensor microseconds
    let gyro: SIMD3<Double>      // rad/s
    let accel: SIMD3<Double>     // m/s², gravity included
    /// Raw counts as the IMU sent them: gyro x, y, z, accel x, y, z (kept for raw recordings).
    let rawCounts: [Int16]
    /// BMI160 sensor time (24-bit, 39.0625 µs ticks) and raw temperature, when the packet carries them.
    var sensorTime: UInt32? = nil
    var temperatureRaw: Int16? = nil

    /// Any axis at the edge of its range: the real value was larger.
    var isClipped: Bool { rawCounts.contains { $0 == .max || $0 == .min } }
}

enum SensorWireFormat: String {
    case dojogoV1 = "dojogo_ble_v1"
    case legacy = "kendoimu_legacy"
}

/// Scale factors from raw counts, as reported by the sensor's Info characteristic.
struct SensorScale {
    var accelCountsPerG: Double
    var gyroCountsPerDps: Double

    static let dojogoV1Default = SensorScale(accelCountsPerG: 2048, gyroCountsPerDps: 16.4)  // ±16 g, ±2000 °/s
    static let legacy = SensorScale(accelCountsPerG: 16384, gyroCountsPerDps: 16.4)          // ±2 g, ±2000 °/s
}

final class SensorPacketDecoder {
    let format: SensorWireFormat
    var scale: SensorScale

    private(set) var packets = 0
    private(set) var droppedPackets = 0
    private(set) var truncatedPackets = 0
    /// Samples lost on the way: from sequence gaps (batched) or timestamp gaps (26-byte packets).
    private(set) var missingSamples = 0
    /// Samples per packet in the latest batched packet (0 = one-sample packets).
    private(set) var batchSize = 0

    /// The legacy sketch samples every 5000 µs (200 Hz).
    static let legacyPeriodUs: UInt64 = 5000

    private var lastT32: UInt32?
    private var wrapOffset: UInt64 = 0
    private var lastSeq: UInt16?
    private var lastLegacyUs: UInt64?

    private static let gravity = 9.80665
    private static let degToRad = Double.pi / 180

    init(format: SensorWireFormat) {
        self.format = format
        self.scale = format == .legacy ? .legacy : .dojogoV1Default
    }

    func reset() {
        packets = 0; droppedPackets = 0; truncatedPackets = 0; missingSamples = 0; batchSize = 0
        lastLegacyUs = nil
        lastT32 = nil; wrapOffset = 0; lastSeq = nil
    }

    func decode(_ data: Data) -> [DecodedSample] {
        packets += 1
        switch format {
        case .dojogoV1: return decodeV1(data)
        case .legacy:
            // A batched packet: version 1, length 8 + 14n. A 26-byte packet is never that size.
            if data.count != 26, data.count >= 22, data.u8(0) == 1,
               data.count == 8 + 14 * Int(data.u8(1)) {
                return decodeV1(data)
            }
            return decodeLegacy(data)
        }
    }

    // MARK: - DojoGo v1: [ver u8][n u8][seq u16][t0 u32] + n × [dt u16][gyro i16×3][accel i16×3]

    private func decodeV1(_ data: Data) -> [DecodedSample] {
        guard data.count >= 8, data[data.startIndex] == 1 else {
            truncatedPackets += 1
            return []
        }
        let n = Int(data.u8(1))
        batchSize = n
        let complete = (data.count - 8) / 14
        if complete < n || data.count != 8 + 14 * n { truncatedPackets += 1 }

        let seq = data.u16(2)
        if let last = lastSeq {
            let gap = Int(seq &- last)
            if gap > 1 {
                droppedPackets += gap - 1
                missingSamples += (gap - 1) * max(n, 1)
            }
        }
        lastSeq = seq

        let t0 = unwrap(data.u32(4))
        return (0..<min(n, complete)).map { i in
            let o = 8 + 14 * i
            return sample(at: t0 + UInt64(data.u16(o)), from: data, gyroAt: o + 2, accelAt: o + 8)
        }
    }

    // MARK: - Legacy KendoIMU: [t u32] + BMI160 registers 0x0C–0x21:
    //   [gyro i16×3][accel i16×3][sensor time u24][status][int status ×4][temperature i16]

    private func decodeLegacy(_ data: Data) -> [DecodedSample] {
        guard data.count >= 16 else {
            truncatedPackets += 1
            return []
        }
        let t = unwrap(data.u32(0))
        if let last = lastLegacyUs, t > last {
            // A gap of ~2 periods = 1 missing sample, etc.
            let periods = Int((Double(t - last) / Double(Self.legacyPeriodUs)).rounded())
            missingSamples += max(0, periods - 1)
        }
        lastLegacyUs = t

        var s = sample(at: t, from: data, gyroAt: 4, accelAt: 10)
        if data.count >= 19 {
            s.sensorTime = UInt32(data.u16(16)) | UInt32(data.u8(18)) << 16
        }
        if data.count >= 26 { s.temperatureRaw = data.i16(24) }
        return [s]
    }

    // MARK: - Helpers

    private func sample(at t: UInt64, from data: Data, gyroAt g: Int, accelAt a: Int) -> DecodedSample {
        let gs = Self.degToRad / scale.gyroCountsPerDps
        let as_ = Self.gravity / scale.accelCountsPerG
        let raw = [data.i16(g), data.i16(g + 2), data.i16(g + 4), data.i16(a), data.i16(a + 2), data.i16(a + 4)]
        return DecodedSample(
            deviceTimeUs: t,
            gyro: SIMD3(Double(raw[0]), Double(raw[1]), Double(raw[2])) * gs,
            accel: SIMD3(Double(raw[3]), Double(raw[4]), Double(raw[5])) * as_,
            rawCounts: raw
        )
    }

    /// The sensor's 32-bit µs counter wraps every ~71.6 min.
    private func unwrap(_ t: UInt32) -> UInt64 {
        if let last = lastT32, t < last, last - t > 0x8000_0000 {
            wrapOffset += 1 << 32
        }
        lastT32 = t
        return wrapOffset + UInt64(t)
    }
}

// MARK: - Little-endian reads (offsets relative to the Data's start)

private extension Data {
    func u8(_ o: Int) -> UInt8 { self[startIndex + o] }
    func u16(_ o: Int) -> UInt16 { UInt16(u8(o)) | UInt16(u8(o + 1)) << 8 }
    func i16(_ o: Int) -> Int16 { Int16(bitPattern: u16(o)) }
    func u32(_ o: Int) -> UInt32 { UInt32(u16(o)) | UInt32(u16(o + 2)) << 16 }
}
