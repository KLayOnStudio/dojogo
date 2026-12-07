// LogCutView.swift
// DojoGo - The forest log stage's session background
//
// The whole screen is a log (side view: bark top and bottom, grain across).
//   Cue (Men!)   — the log glows warm, fading over the cue window (replaces the light cue)
//   Straight cut — a slash runs straight down the middle, the two halves fall apart
//                  left and right, "+1" rises, and a fresh log fades in behind them
//   Miss         — the log shudders and cracks without splitting: from the upper corner
//                  the cut leaned from (a diagonal swing), or a short way down the middle
//                  (twist, or no tenouchi stop). The crack stays until the next cue.
// Straight down only for now; an angled cut showing the swing's tilt can come later.
// The texture is a code-drawn placeholder (LogTexture) until real art exists.

import SwiftUI
import UIKit

struct LogCutView: View {
    let lightTrigger: Int
    let cutTrigger: Int
    let missTrigger: Int
    var crack: CueManager.Crack = .center
    let logs: Int
    let fadeSec: Double

    @State private var seed = 1
    @State private var logImage: UIImage?
    @State private var nextImage: UIImage?
    @State private var imageSize: CGSize = .zero
    @State private var cueStart: Date?
    @State private var cutStart: Date?
    @State private var missStart: Date?
    @State private var shownCrack: CueManager.Crack?
    @State private var crackStart: Date?

    private static let slashSec = 0.12     // the slash runs top to bottom
    private static let fallSec = 0.8       // halves fall apart
    private static let freshSec = 0.45     // the next log fades in
    private static var cutTotal: Double { slashSec + fallSec + freshSec }

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { tl in
                let now = tl.date
                ZStack {
                    Color(red: 0.12, green: 0.09, blue: 0.06)

                    if let next = nextImage, let cut = cutStart {
                        // The fresh log behind the falling halves
                        let t = now.timeIntervalSince(cut) - Self.slashSec - Self.fallSec * 0.5
                        Image(uiImage: next).resizable()
                            .opacity(min(1, max(0, t / Self.freshSec)))
                    }

                    if let img = logImage {
                        halves(img, size: geo.size, now: now)
                    }

                    // A failed cut's crack
                    if let c = shownCrack, let start = crackStart {
                        let t = now.timeIntervalSince(start)
                        let grow = min(1, t / 0.18)
                        let path = Self.crackPath(c, size: geo.size, seed: missTrigger)
                        ZStack {
                            path.trimmedPath(from: 0, to: grow)
                                .stroke(Color(red: 0.84, green: 0.68, blue: 0.44),
                                        style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                                .offset(x: 2, y: 1)
                            path.trimmedPath(from: 0, to: grow)
                                .stroke(Color(red: 0.13, green: 0.08, blue: 0.05),
                                        style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                        }
                        .offset(x: shakeOffset(now))
                    }

                    // Warm glow on the cue
                    if let cue = cueStart {
                        let t = now.timeIntervalSince(cue)
                        Color(red: 1.0, green: 0.72, blue: 0.38)
                            .opacity(0.45 * max(0, 1 - t / fadeSec))
                            .blendMode(.plusLighter)
                    }

                    // The slash
                    if let cut = cutStart {
                        let t = now.timeIntervalSince(cut)
                        let draw = min(1, t / Self.slashSec)
                        let fade = max(0, 1 - (t - Self.slashSec) / 0.35)
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: 4, height: geo.size.height * draw)
                            .shadow(color: .white, radius: 8)
                            .opacity(fade)
                            .position(x: geo.size.width / 2, y: geo.size.height * draw / 2)

                        // +1 rising
                        let rise = min(1, t / 1.1)
                        HStack(spacing: 6) {
                            Image("logSprite").interpolation(.none).resizable().frame(width: 32, height: 32)
                            Text("+1").font(.pixelify(size: 28, weight: .bold)).foregroundColor(.white)
                        }
                        .shadow(color: .black.opacity(0.6), radius: 3)
                        .opacity(1 - max(0, rise - 0.6) / 0.4)
                        .position(x: geo.size.width / 2, y: geo.size.height * (0.5 - 0.12 * rise))
                    }

                    // Logs so far, low and quiet (the phone is on the shinai: peripheral only)
                    VStack {
                        Spacer()
                        HStack(spacing: 6) {
                            Image("logSprite").interpolation(.none).resizable().frame(width: 24, height: 24)
                            Text("× \(logs)").font(.pixelify(size: 18, weight: .bold)).foregroundColor(.white.opacity(0.85))
                        }
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.black.opacity(0.45))
                        .padding(.bottom, max(geo.safeAreaInsets.bottom, 16) + 24)
                    }
                }
            }
            .onAppear { prepare(geo.size) }
            .onChange(of: geo.size) { _, size in prepare(size) }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onChange(of: lightTrigger) { _, _ in
            cueStart = Date()
            shownCrack = nil      // a fresh try: the crack goes with the next cue
        }
        .onChange(of: cutTrigger) { _, _ in cut() }
        .onChange(of: missTrigger) { _, _ in
            cueStart = nil
            missStart = Date()
            shownCrack = crack
            crackStart = Date()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    /// The log as two halves: whole until a cut, then falling apart.
    @ViewBuilder
    private func halves(_ img: UIImage, size: CGSize, now: Date) -> some View {
        let fall: Double = {
            guard let cut = cutStart else { return 0 }
            let t = (now.timeIntervalSince(cut) - Self.slashSec) / Self.fallSec
            let c = min(1, max(0, t))
            return c * c   // ease in: they drop away
        }()
        let shake = shakeOffset(now)
        ForEach([0, 1], id: \.self) { side in
            let dir: CGFloat = side == 0 ? -1 : 1
            Image(uiImage: img).resizable()
                .frame(width: size.width, height: size.height)
                .mask(HStack(spacing: 0) {
                    Rectangle().fill(side == 0 ? Color.black : Color.clear)
                    Rectangle().fill(side == 1 ? Color.black : Color.clear)
                })
                .rotationEffect(.degrees(Double(dir) * 7 * fall),
                                anchor: side == 0 ? .bottomLeading : .bottomTrailing)
                .offset(x: dir * size.width * 0.45 * CGFloat(fall) + shake, y: size.height * 0.08 * CGFloat(fall))
                .opacity(1 - fall)
        }
    }

    private func shakeOffset(_ now: Date) -> CGFloat {
        guard let miss = missStart else { return 0 }
        let t = now.timeIntervalSince(miss)
        guard t < 0.45 else { return 0 }
        return CGFloat(sin(t * 55) * 9 * (1 - t / 0.45))
    }

    /// A jagged crack that doesn't make it through: from the upper corner the cut came
    /// from toward the middle, or a short way straight down from the top.
    static func crackPath(_ crack: CueManager.Crack, size: CGSize, seed: Int) -> Path {
        let w = size.width, h = size.height
        let (start, end): (CGPoint, CGPoint) = {
            switch crack {
            case .fromLeft: return (CGPoint(x: w * 0.12, y: h * 0.08), CGPoint(x: w * 0.5, y: h * 0.52))
            case .fromRight: return (CGPoint(x: w * 0.88, y: h * 0.08), CGPoint(x: w * 0.5, y: h * 0.52))
            case .center: return (CGPoint(x: w * 0.5, y: h * 0.06), CGPoint(x: w * 0.52, y: h * 0.36))
            }
        }()
        let steps = 9
        var rng = UInt64(truncatingIfNeeded: seed &* 2_654_435_761 &+ 97)
        func jitter() -> CGFloat {
            rng = rng &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return CGFloat(Int(rng >> 33) % 1000) / 1000 - 0.5
        }
        var p = Path()
        p.move(to: start)
        for i in 1...steps {
            let f = CGFloat(i) / CGFloat(steps)
            let base = CGPoint(x: start.x + (end.x - start.x) * f, y: start.y + (end.y - start.y) * f)
            let j: CGFloat = i == steps ? 0 : 26 * (1 - f * 0.5)
            p.addLine(to: CGPoint(x: base.x + jitter() * j, y: base.y + jitter() * j * 0.4))
        }
        return p
    }

    private func prepare(_ size: CGSize) {
        guard size.width > 0, size != imageSize else { return }
        imageSize = size
        logImage = LogTexture.image(size: size, seed: seed)
        nextImage = LogTexture.image(size: size, seed: seed + 1)
    }

    private func cut() {
        cueStart = nil
        missStart = nil
        cutStart = Date()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.cutTotal) {
            // The fresh log becomes the log; make the one after it
            seed += 1
            logImage = nextImage
            cutStart = nil
            nextImage = LogTexture.image(size: imageSize, seed: seed + 1)
        }
    }
}

/// Placeholder log art, drawn in pixel cells: bark bands top and bottom, wood with
/// wavy grain across, and a couple of knots. Different per seed.
enum LogTexture {
    private static let cell: CGFloat = 6

    private static func rgb(_ r: Int, _ g: Int, _ b: Int) -> UIColor {
        UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }
    private static let wood0 = rgb(196, 150, 98), wood1 = rgb(186, 140, 90), grain = rgb(152, 106, 64)
    private static let bark0 = rgb(74, 52, 36), bark1 = rgb(88, 62, 42), bark2 = rgb(58, 40, 28)
    private static let cambium = rgb(214, 174, 112), knot = rgb(112, 74, 44)

    private static func hash(_ x: Int, _ y: Int, _ s: Int) -> Double {
        var h = UInt64(bitPattern: Int64(x &* 73_856_093 ^ y &* 19_349_663 ^ s &* 83_492_791))
        h ^= h >> 13; h = h &* 0x5bd1e995; h ^= h >> 15
        return Double(h % 10_000) / 10_000
    }

    static func image(size: CGSize, seed: Int) -> UIImage {
        let cols = Int((size.width / cell).rounded(.up)), rows = Int((size.height / cell).rounded(.up))
        let barkRows = max(4, rows / 8)
        // Two knots somewhere in the wood
        let knots = (0..<2).map { k -> (Double, Double) in
            (Double(cols) * (0.2 + 0.6 * hash(k, 1, seed)),
             Double(barkRows + 4) + Double(rows - 2 * barkRows - 8) * hash(k, 2, seed))
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let c = ctx.cgContext
            for r in 0..<rows {
                for col in 0..<cols {
                    let n = hash(col, r, seed)
                    var color: UIColor
                    if r < barkRows || r >= rows - barkRows {
                        let streak = hash(col, 0, seed + 7) > 0.62
                        color = streak ? bark2 : (n > 0.5 ? bark1 : bark0)
                        if r == barkRows - 1 || r == rows - barkRows { color = cambium }
                    } else {
                        let x = Double(col), y = Double(r)
                        let g = sin(y * 0.55 + 1.8 * sin(x * 0.045 + Double(seed)))
                        color = g > 0.86 ? grain : (n > 0.5 ? wood0 : wood1)
                        for (kx, ky) in knots {
                            let d = (((x - kx) * 0.55) * ((x - kx) * 0.55) + (y - ky) * (y - ky)).squareRoot()
                            if d < 1.3 { color = knot } else if d > 2.0 && d < 2.6 { color = grain }
                        }
                    }
                    c.setFillColor(color.cgColor)
                    c.fill(CGRect(x: CGFloat(col) * cell, y: CGFloat(r) * cell, width: cell, height: cell))
                }
            }
        }
    }
}

#if DEBUG
/// Debug: the log stage's visuals on a loop (cue → straight cut → cue → miss), no swings
/// needed. Launch with -logPreview.
struct LogCutPreviewView: View {
    @State private var light = 0
    @State private var cut = 0
    @State private var miss = 0
    @State private var logs = 0

    @State private var crack: CueManager.Crack = .fromRight

    var body: some View {
        LogCutView(lightTrigger: light, cutTrigger: cut, missTrigger: miss, crack: crack, logs: logs, fadeSec: 2)
            .task {
                while !Task.isCancelled {
                    light += 1
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    cut += 1; logs += 1
                    try? await Task.sleep(nanoseconds: 2_600_000_000)
                    light += 1
                    try? await Task.sleep(nanoseconds: 900_000_000)
                    crack = [.fromRight, .fromLeft, .center][miss % 3]
                    miss += 1
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                }
            }
    }
}
#endif

#if DEBUG
/// Debug: the end-of-session log catch with 5 logs. Launch with -logCatchPreview.
struct LogCatchPreviewView: View {
    @State private var result: Int?
    var body: some View {
        if let result {
            Text("CAUGHT \(result)").font(.pixelifyHeadline).foregroundColor(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black)
        } else {
            LogCatchView(count: 5) { result = $0 }
        }
    }
}
#endif
