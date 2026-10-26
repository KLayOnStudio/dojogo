// IMUSource.swift
// DojoGo - Common interface for anything that produces IMUSamples
//
// The phone's CoreMotion (RealIMUManager / MockIMUManager) and the external
// shinai sensor (ShinaiSensorManager) all conform, so GameViewModel and the
// detectors don't care where samples come from. See docs/SHINAI_SENSOR_PLAN.md.

import Foundation

protocol IMUSource: AnyObject {
    var isRecording: Bool { get }
    /// Samples captured since the last startRecording().
    var samples: [IMUSample] { get }
    /// Called for every new sample on the main thread (live strike detection).
    var onSample: ((IMUSample) -> Void)? { get set }
    func startRecording()
    func stopRecording()
}
