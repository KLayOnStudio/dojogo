// SessionMotionExport.swift
// DojoGo - DEBUG: write a finished session's motion samples to a CSV for offline analysis
//
// Shared from the report screen (debug builds only), e.g. to test swing
// straightness on real swings. One row per sample, phone frame:
//   ts_ns, ax..az (gravity removed, m/s²), gx..gz (rad/s), qw..qz (attitude),
//   raw_ax..raw_az (gravity included, m/s²)

#if DEBUG
import Foundation

enum SessionMotionExport {
    static func write(samples: [IMUSample], mode: SensorMode, cues: [CueEvent]) -> URL? {
        guard !samples.isEmpty else { return nil }
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd_HHmmss"
        stamp.locale = Locale(identifier: "en_US_POSIX")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("dojogo_motion_\(stamp.string(from: Date()))_\(mode.rawValue).csv")

        var out = "# dojogo session motion v1\n# sensor_mode=\(mode.rawValue) samples=\(samples.count)\n"
        for c in cues {
            out += "# cue index=\(c.cueIndex) type=\(c.cueType) scheduled_ms=\(c.scheduledAtMs)"
                + " action_ms=\(c.userActionAtMs.map(String.init) ?? "")\n"
        }
        out += "ts_ns,ax,ay,az,gx,gy,gz,qw,qx,qy,qz,raw_ax,raw_ay,raw_az\n"
        for s in samples {
            out += "\(s.ts_ns),\(s.ax),\(s.ay),\(s.az),\(s.gx),\(s.gy),\(s.gz),"
                + "\(s.qw),\(s.qx),\(s.qy),\(s.qz),\(s.raw_ax),\(s.raw_ay),\(s.raw_az)\n"
        }
        do {
            try out.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}
#endif
