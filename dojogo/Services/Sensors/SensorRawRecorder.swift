// SensorRawRecorder.swift
// DojoGo - Saves the shinai sensors' raw streams to a CSV file for analysis
//
// One file per recording, in Documents/sensor_recordings, with every sensor's
// samples as the IMU sent them (raw counts, the controller's µs clock, BMI160
// sensor time) plus the phone time each packet arrived. Nothing is processed,
// so recordings stay useful while the processing changes. Shared off the phone
// from the sensor test screen.
//
// File layout:
//   # comment lines: format version, start time, one "# sensor ..." line per sensor
//   role,device_us,arrival_ns,gx,gy,gz,ax,ay,az,sensor_time,temp
//   tsuba,12345678,1763300000000000000,-12,40,3,201,-16000,512,4400123,-312
//
// device_us is unwrapped (keeps counting past the 32-bit wrap). Convert counts
// with the sensor line's accel_counts_per_g / gyro_counts_per_dps.

import Foundation

final class SensorRawRecorder {
    private(set) var isRecording = false
    private(set) var startedAt: Date?
    private(set) var sampleCount = 0
    private(set) var fileURL: URL?

    private var handle: FileHandle?
    private var buffer = ""
    private var describedSensors = Set<String>()

    static var directory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("sensor_recordings", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    /// Recordings on this phone, newest first.
    static func recordings() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return urls.filter { $0.pathExtension == "csv" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    static func delete(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    /// `label` goes in the file name, e.g. "test" or "session".
    func start(label: String) {
        stop()
        let now = Date()
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd_HHmmss"
        stamp.locale = Locale(identifier: "en_US_POSIX")
        let url = Self.directory.appendingPathComponent("\(stamp.string(from: now))_\(label).csv")
        guard FileManager.default.createFile(atPath: url.path, contents: nil),
              let h = try? FileHandle(forWritingTo: url) else { return }

        handle = h
        fileURL = url
        startedAt = now
        sampleCount = 0
        describedSensors.removeAll()
        buffer = "# dojogo raw sensor recording v1\n"
            + "# started=\(ISO8601DateFormatter().string(from: now)) phone_ns=\(Self.nowNs())\n"
        isRecording = true
    }

    /// One line per sensor, written the first time it appears in this recording.
    func describe(role: String, name: String, format: String, scale: SensorScale, periodUs: UInt64) {
        guard isRecording, !describedSensors.contains(role) else { return }
        describedSensors.insert(role)
        buffer += "# sensor role=\(role) name=\(name) format=\(format)"
            + " accel_counts_per_g=\(scale.accelCountsPerG) gyro_counts_per_dps=\(scale.gyroCountsPerDps)"
            + " period_us=\(periodUs)\n"
    }

    func append(role: String, sample s: DecodedSample, arrivalNs: Int64) {
        guard isRecording else { return }
        if sampleCount == 0 {
            buffer += "role,device_us,arrival_ns,gx,gy,gz,ax,ay,az,sensor_time,temp\n"
        }
        let r = s.rawCounts
        buffer += "\(role),\(s.deviceTimeUs),\(arrivalNs),\(r[0]),\(r[1]),\(r[2]),\(r[3]),\(r[4]),\(r[5]),"
            + "\(s.sensorTime.map(String.init) ?? ""),\(s.temperatureRaw.map(String.init) ?? "")\n"
        sampleCount += 1
        if buffer.utf8.count > 64_000 { flush() }
    }

    func flush() {
        guard let handle, !buffer.isEmpty else { return }
        handle.write(Data(buffer.utf8))
        buffer = ""
    }

    func stop() {
        guard isRecording else { return }
        flush()
        try? handle?.close()
        handle = nil
        isRecording = false
    }

    static func nowNs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1_000_000_000)
    }
}
