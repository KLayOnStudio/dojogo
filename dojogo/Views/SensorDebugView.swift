// SensorDebugView.swift
// DojoGo - Connect to the shinai sensor and watch its live data
//
// Scan → pick a sensor → live readout: stream health (samples/s, dropped and
// truncated packets), gyro/accel values, a 2 s |ω| trace, and a live strike
// tester running the same StrikeDetector as sessions, for tuning tenouchi.

import SwiftUI
import CoreBluetooth

struct SensorDebugView: View {
    @ObservedObject private var sensor = ShinaiSensorManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var strikeDetector = StrikeDetector()
    @State private var strikes: [String] = []

    private static let lime = Color(red: 0.85, green: 1.0, blue: 0.25)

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
                    if sensor.isConnected {
                        connectedSection
                    } else {
                        scanSection
                    }
                }
                .padding(20)
            }
        }
        .onAppear {
            if !sensor.isConnected {
                sensor.connectRemembered()
                sensor.startScan()
            }
            strikeDetector.onStrike = { strike in
                let line = String(format: "peak %.1f rad/s · stop %.0f ms · %.0f m/s²",
                                  strike.peakOmega, strike.stopMs, strike.peakAccel)
                strikes.insert(line, at: 0)
                if strikes.count > 5 { strikes.removeLast() }
            }
            sensor.onSample = { [strikeDetector] in strikeDetector.process($0) }
        }
        .onDisappear {
            sensor.stopScan()
            sensor.onSample = nil
        }
    }

    // MARK: - Sections

    private var header: some View {
        HStack {
            Text("SHINAI SENSOR")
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

    private var scanSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(statusText)
                .font(.pixelify(size: 13))
                .foregroundColor(.white.opacity(0.7))

            ForEach(sensor.discovered) { device in
                Button(action: { sensor.connect(device) }) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(device.name)
                                .font(.pixelifyBodyBold)
                            Text(device.format == .legacy ? "Test sketch (legacy)" : "DojoGo protocol v1")
                                .font(.pixelify(size: 11))
                                .opacity(0.6)
                        }
                        Spacer()
                        Text("\(device.rssi) dBm")
                            .font(.pixelify(size: 11))
                            .opacity(0.6)
                    }
                    .foregroundColor(.white)
                    .padding(14)
                    .overlay(RoundedRectangle(cornerRadius: 0).stroke(Color.white.opacity(0.3), lineWidth: 1))
                }
            }

            if sensor.discovered.isEmpty {
                Text("Power on the sensor. Its LED blinks while it waits for a connection.")
                    .font(.pixelify(size: 11))
                    .foregroundColor(.white.opacity(0.5))
            }
        }
    }

    private var statusText: String {
        switch sensor.connection {
        case .scanning: return "Searching for sensors…"
        case .connecting(let name): return "Connecting to \(name)…"
        case .disconnected(let name): return "\(name) disconnected."
        default: return "Not connected."
        }
    }

    private var connectedSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Circle().fill(Color.green).frame(width: 8, height: 8)
                Text(sensor.connectedName ?? "Sensor")
                    .font(.pixelifyBodyBold)
                    .foregroundColor(.white)
                Spacer()
                Button("DISCONNECT") { sensor.disconnect(forget: true) }
                    .font(.pixelify(size: 12, weight: .bold))
                    .foregroundColor(.red)
            }

            if sensor.format == .legacy {
                Text("Test sketch: accel clips at ±2 g and drops can't be counted. Flash firmware/dojogo-sensor for full data.")
                    .font(.pixelify(size: 11))
                    .foregroundColor(.orange)
            }
            if let info = sensor.info {
                row("SENSOR", "\(info.sensorModel)\(info.imuFound ? "" : " — NOT FOUND") · fw \(info.firmware)")
                row("RANGE", "±\(info.accelRangeG) g · ±\(info.gyroRangeDps) °/s")
                row("RATE", "\(info.sampleHz) Hz · \(info.samplesPerPacket)/packet")
            }

            sectionTitle("STREAM")
            row("SAMPLES/S", "\(sensor.stats.samplesPerSec)")
            row("PACKETS/S", "\(sensor.stats.packetsPerSec) · \(sensor.stats.maxPacketBytes) B max")
            row("DROPPED", "\(sensor.stats.droppedPackets)", warn: sensor.stats.droppedPackets > 0)
            row("TRUNCATED", "\(sensor.stats.truncatedPackets)", warn: sensor.stats.truncatedPackets > 0)

            if let s = sensor.latest {
                sectionTitle("LIVE")
                row("GYRO rad/s", vec(s.gx, s.gy, s.gz))
                row("ACCEL g", vec(s.raw_ax / 9.81, s.raw_ay / 9.81, s.raw_az / 9.81))
                row("LINEAR m/s²", vec(s.ax, s.ay, s.az))
            }

            sectionTitle("|ω| LAST 2 S")
            OmegaTrace(values: sensor.recentOmega)
                .frame(height: 90)

            sectionTitle("STRIKE TEST")
            if strikes.isEmpty {
                Text("Swing and stop sharply (tenouchi).")
                    .font(.pixelify(size: 11))
                    .foregroundColor(.white.opacity(0.5))
            }
            ForEach(Array(strikes.enumerated()), id: \.offset) { i, line in
                Text(line)
                    .font(.pixelify(size: 12, weight: i == 0 ? .bold : .regular))
                    .foregroundColor(i == 0 ? Self.lime : .white.opacity(0.5))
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

/// |ω| over the last 2 s, 0–20 rad/s, with the strike threshold marked.
private struct OmegaTrace: View {
    let values: [Double]

    private static let maxOmega = 20.0
    private static let strikePeak = 6.0   // StrikeDetector.Config.minPeakOmega

    var body: some View {
        Canvas { ctx, size in
            ctx.stroke(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.2)))
            let ty = size.height * (1 - Self.strikePeak / Self.maxOmega)
            ctx.stroke(Path { p in
                p.move(to: CGPoint(x: 0, y: ty))
                p.addLine(to: CGPoint(x: size.width, y: ty))
            }, with: .color(.yellow.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

            guard values.count > 1 else { return }
            let step = size.width / CGFloat(max(1, values.count - 1))
            var path = Path()
            for (i, v) in values.enumerated() {
                let y = size.height * (1 - min(v, Self.maxOmega) / Self.maxOmega)
                let pt = CGPoint(x: CGFloat(i) * step, y: y)
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            ctx.stroke(path, with: .color(Color(red: 0.85, green: 1.0, blue: 0.25)), lineWidth: 1.5)
        }
    }
}
