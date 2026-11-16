// SensorDebugView.swift
// DojoGo - Connect the shinai sensors (tsuba + tsuka) and watch their live data
//
// Two slots, TSUBA and TSUKA, filled by tapping a found sensor (its name picks
// the slot). For each: stream health (rate by phone and by the sensor's own
// clock, missing samples, clipped samples, longest gap between packets), live
// values, and both |ω| traces overlaid. REC saves both raw streams to a CSV
// (SensorRawRecorder) that can be shared off the phone. The strike tester runs
// the session StrikeDetector on the primary sensor.

import SwiftUI
import CoreBluetooth

struct SensorDebugView: View {
    @ObservedObject private var sensor = ShinaiSensorManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var strikeDetector = StrikeDetector()
    @State private var strikes: [String] = []

    static let lime = Color(red: 0.85, green: 1.0, blue: 0.25)
    static let cyan = Color(red: 0.35, green: 0.85, blue: 1.0)

    static func color(_ role: SensorRole) -> Color { role == .tsuba ? lime : cyan }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if let warning = bluetoothWarning {
                        Text(warning)
                            .font(.pixelify(size: 13, weight: .bold))
                            .foregroundColor(.red)
                    }
                    ForEach(SensorRole.allCases) { slot($0) }
                    foundSection
                    if sensor.onlyOptionalConnected {
                        Text("TSUKA is optional. Connect the main TSUBA sensor to use sensors in a session.")
                            .font(.pixelify(size: 11, weight: .bold))
                            .foregroundColor(.orange)
                    }
                    if sensor.anyConnected {
                        traceSection
                        recordSection
                        strikeSection
                    }
                    recordingsSection
                }
                .padding(20)
            }
        }
        .onAppear {
            // Keep the screen awake: a locked phone pauses the app and stops the sensor data
            UIApplication.shared.isIdleTimerDisabled = true
            sensor.connectRemembered()
            sensor.startScan()
            strikeDetector.onStrike = { strike in
                let line = String(format: "peak %.1f rad/s · stop %.0f ms · %.0f m/s²",
                                  strike.peakOmega, strike.stopMs, strike.peakAccel)
                strikes.insert(line, at: 0)
                if strikes.count > 5 { strikes.removeLast() }
            }
            sensor.onSample = { [strikeDetector] in strikeDetector.process($0) }
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            sensor.stopScan()
            sensor.onSample = nil
            if sensor.isRawRecording && !sensor.isRecording { sensor.stopRawRecording() }
        }
    }

    // MARK: - Sections

    private var header: some View {
        HStack {
            Text("SHINAI SENSORS")
                .font(.pixelifyHeadline)
                .foregroundColor(.white)
            Spacer()
            Button("DONE") { dismiss() }
                .font(.pixelifyBodyBold)
                .foregroundColor(.yellow)
        }
    }

    private var bluetoothWarning: String? {
        switch sensor.bluetoothState {
        case .poweredOff: return "Bluetooth is off. Turn it on in Settings."
        case .unauthorized: return "DojoGo isn't allowed to use Bluetooth. Allow it in Settings."
        case .unsupported: return "This device doesn't support Bluetooth LE."
        default: return nil
        }
    }

    /// One role's card: not connected, connecting, or live stats.
    private func slot(_ role: SensorRole) -> some View {
        let st = sensor.status[role]
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Rectangle().fill(Self.color(role)).frame(width: 10, height: 10)
                Text(role.label)
                    .font(.pixelifyBodyBold)
                    .foregroundColor(Self.color(role))
                Text(st?.name ?? "")
                    .font(.pixelify(size: 12))
                    .foregroundColor(.white.opacity(0.7))
                Spacer()
                if st != nil {
                    Button("DISCONNECT") { sensor.disconnect(role) }
                        .font(.pixelify(size: 11, weight: .bold))
                        .foregroundColor(.red)
                }
            }

            switch st?.state {
            case nil:
                hint(role == .tsuba
                     ? "MAIN · not connected. Tap KendoIMU_tsuba (or KendoIMU) below."
                     : "OPTIONAL · adds trajectory detail. Tap KendoIMU_tsuka below.")
            case .connecting?:
                hint("Connecting…")
            case .reconnecting?:
                Text("Lost connection. Reconnecting…")
                    .font(.pixelify(size: 11))
                    .foregroundColor(.orange)
            case .connected?:
                if let st { liveRows(st) }
            }
        }
        .padding(14)
        .overlay(Rectangle().stroke(Color.white.opacity(0.2), lineWidth: 1))
    }

    @ViewBuilder
    private func liveRows(_ st: ShinaiSensorManager.LinkStatus) -> some View {
        let s = st.stats
        // A batch of n samples takes n × 5 ms to fill, so gaps up to that are expected
        let batchMs = Double(max(1, s.batchSize)) * 5
        row("RECEIVED", "\(s.samplesPerSec)/s · \(s.packetsPerSec) packets/s")
        row("PACKETS", s.batchSize > 0 ? "\(s.batchSize) samples · \(s.maxPacketBytes) B" : "1 sample (unbatched sketch)",
            warn: s.batchSize == 0)
        row("SENSOR CLOCK", s.deviceHz > 0 ? String(format: "%.1f Hz", s.deviceHz) : "–")
        row("LONGEST GAP", String(format: "%.0f ms", s.maxGapMs), warn: s.maxGapMs > batchMs + 40)
        row("MISSING", "\(s.missingSamples) samples", warn: s.missingSamples > 0)
        if s.batchSize > 0 || st.format == .dojogoV1 {
            row("LOST PACKETS", "\(s.droppedPackets)", warn: s.droppedPackets > 0)
            row("TRUNCATED", "\(s.truncatedPackets)", warn: s.truncatedPackets > 0)
        }
        row("RANGE", st.accelRangeG.map { "±\($0) g · ±2000 °/s" } ?? "measuring… hold still")
        row("CLIPPED", "\(s.clippedSamples) samples", warn: s.clippedSamples > 0)
        if let v = st.latest {
            row("GYRO rad/s", vec(v.gx, v.gy, v.gz))
            row("ACCEL g", vec(v.raw_ax / 9.81, v.raw_ay / 9.81, v.raw_az / 9.81))
        }
    }

    private var foundSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle(sensor.isScanning ? "FOUND · SEARCHING…" : "FOUND")
            let linked = Set(sensor.status.values.map(\.id))
            let free = sensor.discovered.filter { !linked.contains($0.id) }
            if free.isEmpty {
                hint(sensor.discovered.isEmpty
                     ? "Power on a sensor. It shows here while it's waiting for a connection."
                     : "All found sensors are connected.")
            }
            ForEach(free) { device in
                Button(action: { sensor.connect(device) }) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(device.name)
                                .font(.pixelifyBodyBold)
                            Text("→ \(device.role.label)\(device.format == .legacy ? " · test sketch" : " · DojoGo v1")")
                                .font(.pixelify(size: 11))
                                .foregroundColor(Self.color(device.role))
                        }
                        Spacer()
                        Text("\(device.rssi) dBm")
                            .font(.pixelify(size: 11))
                            .opacity(0.6)
                    }
                    .foregroundColor(.white)
                    .padding(14)
                    .overlay(Rectangle().stroke(Color.white.opacity(0.3), lineWidth: 1))
                }
            }
        }
    }

    private var traceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("|ω| LAST 2 S")
            OmegaTrace(traces: SensorRole.allCases.compactMap { r in
                sensor.status[r].map { (Self.color(r), $0.recentOmega) }
            })
            .frame(height: 110)
            hint("Both sensors are on one shinai, so the two lines should rise and fall together.")
        }
    }

    private var recordSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("RECORD RAW DATA")
            HStack(spacing: 14) {
                Button(action: {
                    sensor.isRawRecording ? sensor.stopRawRecording() : sensor.startRawRecording()
                }) {
                    Text(sensor.isRawRecording ? "■ STOP" : "● REC")
                        .font(.pixelifyBodyBold)
                        .foregroundColor(sensor.isRawRecording ? .black : .red)
                        .frame(width: 110, height: 40)
                        .background(sensor.isRawRecording ? Color.red : Color.clear)
                        .overlay(Rectangle().stroke(Color.red, lineWidth: 2))
                }
                .disabled(sensor.isRecording)   // a session is recording
                if sensor.isRawRecording, let start = sensor.rawRecordingStartedAt {
                    TimelineView(.periodic(from: start, by: 1)) { ctx in
                        Text("\(Int(ctx.date.timeIntervalSince(start)))s · \(sensor.rawSampleCount) samples")
                            .font(.pixelify(size: 12, weight: .bold))
                            .foregroundColor(.white)
                    }
                }
            }
            hint("Saves both sensors' raw readings (counts, sensor clock, phone arrival time) to a CSV.")
        }
    }

    private var strikeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("STRIKE TEST · TSUBA")
            if !sensor.isConnected {
                hint("Runs on the main TSUBA sensor.")
            } else if strikes.isEmpty {
                hint("Swing and stop sharply (tenouchi).")
            }
            ForEach(Array(strikes.enumerated()), id: \.offset) { i, line in
                Text(line)
                    .font(.pixelify(size: 12, weight: i == 0 ? .bold : .regular))
                    .foregroundColor(i == 0 ? Self.lime : .white.opacity(0.5))
            }
        }
    }

    private var recordingsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !sensor.recordings.isEmpty {
                sectionTitle("RECORDINGS")
                ForEach(sensor.recordings.prefix(10), id: \.self) { url in
                    HStack {
                        Text(url.deletingPathExtension().lastPathComponent)
                            .font(.pixelify(size: 12))
                            .foregroundColor(.white)
                        Spacer()
                        ShareLink(item: url) {
                            Text("SHARE")
                                .font(.pixelify(size: 11, weight: .bold))
                                .foregroundColor(.yellow)
                        }
                        Button("✕") { sensor.deleteRecording(url) }
                            .font(.pixelify(size: 12, weight: .bold))
                            .foregroundColor(.gray)
                            .padding(.leading, 12)
                    }
                }
            }
        }
    }

    // MARK: - Pieces

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.pixelify(size: 12, weight: .bold))
            .foregroundColor(.yellow)
            .padding(.top, 4)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.pixelify(size: 11))
            .foregroundColor(.white.opacity(0.5))
    }

    private func row(_ label: String, _ value: String, warn: Bool = false) -> some View {
        HStack {
            Text(label)
                .font(.pixelify(size: 12))
                .foregroundColor(.white.opacity(0.6))
            Spacer()
            Text(value)
                .font(.pixelify(size: 12, weight: .bold))
                .foregroundColor(warn ? .orange : .white)
        }
    }

    private func vec(_ x: Float, _ y: Float, _ z: Float) -> String {
        String(format: "%6.2f %6.2f %6.2f", x, y, z)
    }
}

/// |ω| over the last 2 s for each sensor, 0–20 rad/s, with the strike threshold marked.
private struct OmegaTrace: View {
    let traces: [(Color, [Double])]

    private static let maxOmega = 20.0
    private static let strikePeak = 6.0   // StrikeDetector.Config.minPeakOmega
    private static let history = 400.0    // samples across the width (2 s at 200 Hz)

    var body: some View {
        Canvas { ctx, size in
            ctx.stroke(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.2)))
            let ty = size.height * (1 - Self.strikePeak / Self.maxOmega)
            ctx.stroke(Path { p in
                p.move(to: CGPoint(x: 0, y: ty))
                p.addLine(to: CGPoint(x: size.width, y: ty))
            }, with: .color(.yellow.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

            for (color, values) in traces where values.count > 1 {
                // Right-aligned, so both traces end at "now"
                let step = size.width / CGFloat(Self.history - 1)
                let x0 = size.width - CGFloat(values.count - 1) * step
                var path = Path()
                for (i, v) in values.enumerated() {
                    let pt = CGPoint(x: x0 + CGFloat(i) * step,
                                     y: size.height * (1 - min(v, Self.maxOmega) / Self.maxOmega))
                    if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                ctx.stroke(path, with: .color(color), lineWidth: 1.5)
            }
        }
    }
}
