// SensorPacketDecoder.swift
// DojoGo - Turns BLE sensor packets into timestamped samples in SI units
//
// One decoder per wire format (docs/SHINAI_SENSOR_PLAN.md §5):
//   .dojogoV1  — batched packets with sequence numbers (firmware/dojogo-sensor)
//   .legacy    — the original KendoIMU test sketch: one 26-byte sample per packet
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

    private var lastT32: UInt32?
    private var wrapOffset: UInt64 = 0
    private var lastSeq: UInt16?

    private static let gravity = 9.80665
    private static let degToRad = Double.pi / 180

    init(format: SensorWireFormat) {
        self.format = format
        self.scale = format == .legacy ? .legacy : .dojogoV1Default
    }

    func reset() {
        packets = 0; droppedPackets = 0; truncatedPackets = 0
        lastT32 = nil; wrapOffset = 0; lastSeq = nil
    }

    func decode(_ data: Data) -> [DecodedSample] {
        packets += 1
        switch format {
        case .dojogoV1: return decodeV1(data)
        case .legacy: return decodeLegacy(data)
        }
    }

    // MARK: - DojoGo v1: [ver u8][n u8][seq u16][t0 u32] + n × [dt u16][gyro i16×3][accel i16×3]

    private func decodeV1(_ data: Data) -> [DecodedSample] {
        guard data.count >= 8, data[data.startIndex] == 1 else {
            truncatedPackets += 1
            return []
        }
        let n = Int(data.u8(1))
        let complete = (data.count - 8) / 14
        if complete < n || data.count != 8 + 14 * n { truncatedPackets += 1 }

        let seq = data.u16(2)
        if let last = lastSeq {
            let gap = Int(seq &- last)
            if gap > 1 { droppedPackets += gap - 1 }
        }
        lastSeq = seq

        let t0 = unwrap(data.u32(4))
        return (0..<min(n, complete)).map { i in
            let o = 8 + 14 * i
            return sample(at: t0 + UInt64(data.u16(o)), from: data, gyroAt: o + 2, accelAt: o + 8)
        }
    }

    // MARK: - Legacy KendoIMU: [t u32][gyro i16×3][accel i16×3][…12 more bytes]

    private func decodeLegacy(_ data: Data) -> [DecodedSample] {
        guard data.count >= 16 else {
            truncatedPackets += 1
            return []
        }
        return [sample(at: unwrap(data.u32(0)), from: data, gyroAt: 4, accelAt: 10)]
    }

    // MARK: - Helpers

    private func sample(at t: UInt64, from data: Data, gyroAt g: Int, accelAt a: Int) -> DecodedSample {
        let gs = Self.degToRad / scale.gyroCountsPerDps
        let as_ = Self.gravity / scale.accelCountsPerG
        return DecodedSample(
            deviceTimeUs: t,
            gyro: SIMD3(Double(data.i16(g)), Double(data.i16(g + 2)), Double(data.i16(g + 4))) * gs,
            accel: SIMD3(Double(data.i16(a)), Double(data.i16(a + 2)), Double(data.i16(a + 4))) * as_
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
