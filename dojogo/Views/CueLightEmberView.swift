// CueLightEmberView.swift
// DojoGo - Warm cue light that scatters into embers, which gather into hotaru
//
// Driven by counters on CueManager:
//   lightTrigger   — Men! cue fired: light snaps on, then dims over fadeSec
//   shatterTrigger — strike (tenouchi stop) inside the cue window: the lit screen
//                    pixelizes into ember-sized tiles of varied shade, which break
//                    away in a wave from the strike point; some stay on as embers
//   scatterTrigger — proper swing without a detected strike (fallback): light
//                    fades and embers burst out
//   hotaruTrigger  — streak of proper swings: live embers gather into a hotaru
//
// Embers are solid pixel squares (placeholder art). Each one bursts outward,
// slows, keeps drifting away from center (biased upward) while wobbling and
// slowly blinking, and cools gold → amber → red → out over its lifetime.
// More light left at the moment of the swing = more embers.
//
// Ember lifetime follows the cue rhythm (~1.6 cue intervals): at the next swing a
// burst is fading and red, and by the swing after it's gone. So a broken streak
// just lets the embers die out — no separate failure animation.
//
// Gathering: every live ember becomes a simulated particle with mass ∝ area.
// Particles attract each other (softened N-body gravity) and a heavy seed placed
// at the densest spot, so they always collapse into one cluster. Particles that
// reach the seed are absorbed and the hotaru grows. Once formed, the hotaru
// wanders the screen, dimmed, for the rest of the session.
//
// Collecting (after Yame): the screen dims, a bottle appears, and the hotaru
// breathe brighter with a swelling glow. No instructions — touching one sends it
// arcing up and away (shrinking) and down into the bottle, which fills.
// Uncaught hotaru drift off screen after ~4–5s. Once none are left (caught or
// gone), the scene hands off to the report.

import SwiftUI

struct CueLightEmberView: View {
    let lightTrigger: Int
    let scatterTrigger: Int
    let shatterTrigger: Int
    var strikeIntensity: Double = 0.5   // 0...1, scales how hard the glass is blown out
    let hotaruTrigger: Int
    let fadeSec: Double
    var isCollecting: Bool = false
    var onAllCollected: (_ caught: Int) -> Void = { _ in }
    /// Debug builds: spawn this many hotaru on appear (see HotaruPreviewView),
    /// and with `debugAutoCatch`, catch them one by one once collecting starts.
    var debugHotaru: Int = 0
    var debugAutoCatch = false

    @State private var lightStart: Date?
    @State private var scatterStart: Date?
    @State private var lightBroken = false   // shattered: tiles replace the full-screen fill
    @State private var lastCueDate: Date?
    @State private var cueIntervalSec: Double = 7   // estimate until two cues have fired
    @State private var field = EmberField()
    @State private var isIdle = true
    @State private var cleanupTask: Task<Void, Never>?

    private static let warmAmber = Color(red: 1.0, green: 0.72, blue: 0.38)
    private static let peakOpacity = 0.9
    private static let snapOnSec = 0.06
    private static let scatterSec = 0.18
    private static let gatherDelaySec = 0.8   // let the last burst read before gathering
    private static let minShatterAlpha = 0.35 // a late strike still visibly breaks something

    var body: some View {
        TimelineView(.animation(paused: isIdle)) { timeline in
            Canvas { ctx, size in
                let now = timeline.date
                let light = lightOpacity(at: now)
                if light > 0 {
                    ctx.fill(Path(CGRect(origin: .zero, size: size)),
                             with: .color(Self.warmAmber.opacity(light)))
                }
                field.step(now: now, size: size)
                field.draw(in: &ctx, now: now, size: size)
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .gesture(
            // Touch-down (and sliding across) catches; no need for a clean tap
            DragGesture(minimumDistance: 0)
                .onChanged { value in catchHotaru(at: value.location) }
        )
        .allowsHitTesting(isCollecting)
        .onAppear {
            #if DEBUG
            if debugHotaru > 0 {
                field.debugSpawnHotaru(debugHotaru)
                scheduleCleanup()
            }
            #endif
        }
        #if DEBUG
        .task(id: isCollecting) {
            guard isCollecting, debugAutoCatch else { return }
            for _ in 0..<debugHotaru {
                try? await Task.sleep(nanoseconds: 700_000_000)
                field.debugCatchOne(now: Date())
            }
        }
        #endif
        .onChange(of: isCollecting) { _, collecting in
            guard collecting else { return }
            field.beginCollecting(now: Date())
            scheduleCleanup()
            watchForFinish()
        }
        .onChange(of: lightTrigger) { _, _ in
            let now = Date()
            if let last = lastCueDate {
                cueIntervalSec = now.timeIntervalSince(last)
            }
            lastCueDate = now
            lightStart = now
            scatterStart = nil
            lightBroken = false
            scheduleCleanup()
        }
        .onChange(of: shatterTrigger) { _, _ in
            let now = Date()
            let opacity = lightOpacity(at: now)
            lightBroken = true
            field.shatter(now: now, lightAlpha: max(opacity, Self.minShatterAlpha),
                          lightLevel: opacity / Self.peakOpacity, intensity: strikeIntensity,
                          cueIntervalSec: cueIntervalSec)
            scheduleCleanup()
        }
        .onChange(of: scatterTrigger) { _, _ in
            let now = Date()
            let light = lightOpacity(at: now) / Self.peakOpacity  // 0...1
            scatterStart = now
            field.scatter(now: now, lightLevel: light, cueIntervalSec: cueIntervalSec)
            scheduleCleanup()
        }
        .onChange(of: hotaruTrigger) { _, _ in
            field.requestGather(at: Date().addingTimeInterval(Self.gatherDelaySec))
            scheduleCleanup()
        }
    }

    // MARK: - Collecting

    private func catchHotaru(at point: CGPoint) {
        _ = field.catchHotaru(at: point, now: Date())
    }

    /// Hand off to the report once every hotaru is caught or has drifted away.
    private func watchForFinish() {
        Task { @MainActor in
            while !field.isCollectionFinished(now: Date()) {
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            // Let the bottle (and its count) settle before moving on
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            onAllCollected(field.caughtCount)
        }
    }

    // MARK: - Light

    private func lightOpacity(at now: Date) -> Double {
        guard let start = lightStart, !lightBroken else { return 0 }
        let t = now.timeIntervalSince(start)
        var opacity: Double
        if t < Self.snapOnSec {
            opacity = Self.peakOpacity * max(0, t) / Self.snapOnSec
        } else {
            // Holds bright, then falls off (cosine ease)
            let p = min(1, (t - Self.snapOnSec) / fadeSec)
            opacity = Self.peakOpacity * 0.5 * (1 + cos(.pi * p))
        }
        if let scatter = scatterStart {
            opacity *= max(0, 1 - now.timeIntervalSince(scatter) / Self.scatterSec)
        }
        return opacity
    }

    /// Pause the timeline once the light and the field have nothing left to animate.
    private func scheduleCleanup() {
        isIdle = false
        cleanupTask?.cancel()
        let lightEnd = lightStart?.addingTimeInterval(Self.snapOnSec + fadeSec) ?? .distantPast
        let end = max(lightEnd, field.quietDate)
        guard end != .distantFuture else { return }   // hotaru alive: keep animating
        let wait = end.timeIntervalSinceNow + 0.1
        cleanupTask = Task { @MainActor in
            if wait > 0 {
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
            guard !Task.isCancelled else { return }
            lightStart = nil
            scatterStart = nil
            field.prune(now: Date())
            isIdle = field.quietDate <= Date()
        }
    }
}

// MARK: - Ember Field

/// Mutable particle state, stepped from inside the Canvas each frame.
/// A reference type so the per-frame simulation doesn't invalidate the view.
private final class EmberField {
    private var embers: [Ember] = []
    private var pendingGather: Date?
    private var gathering: Gathering?
    private var hotarus: [Hotaru] = []
    private var collecting: Collecting?
    private var shards: Shatter?
    private var canvasSize: CGSize = .zero
    private var lastStep: Date?
    private var debugPendingHotaru = 0

    private static let maxEmbers = 400
    private static let lifetimeCues = 1.6   // ember lifetime in cue intervals
    private static let pixelGrid: CGFloat = 2

    /// When the field will have nothing left to animate (.distantFuture if a hotaru is alive).
    var quietDate: Date {
        if !hotarus.isEmpty || gathering != nil || pendingGather != nil || collecting != nil
            || debugPendingHotaru > 0 {
            return .distantFuture
        }
        return max(embers.map(\.deathDate).max() ?? .distantPast, shards?.endDate ?? .distantPast)
    }

    func scatter(now: Date, lightLevel: Double, cueIntervalSec: Double) {
        let count = 24 + Int(40 * lightLevel)
        let lifetime = min(max(cueIntervalSec * Self.lifetimeCues, 5), 16)
        prune(now: now)
        embers = Array((embers + (0..<count).map { _ in Ember.random(born: now, lifetime: lifetime) })
            .suffix(Self.maxEmbers))
    }

    /// Break the lit screen into tiles; some of them stay on as embers.
    func shatter(now: Date, lightAlpha: Double, lightLevel: Double, intensity: Double,
                 cueIntervalSec: Double) {
        guard canvasSize != .zero else { return }
        let s = Shatter(start: now, size: canvasSize, alpha: lightAlpha, intensity: intensity)
        let lifetime = min(max(cueIntervalSec * Self.lifetimeCues, 5), 16)
        let survivors = s.takeSurvivors(30 + Int(50 * lightLevel))
        prune(now: now)
        embers = Array((embers + survivors.map { p in
            Ember.random(born: now, lifetime: lifetime,
                         origin: CGPoint(x: p.x / canvasSize.width, y: p.y / canvasSize.height))
        }).suffix(Self.maxEmbers))
        shards = s
    }

    func requestGather(at date: Date) {
        pendingGather = date
    }

    #if DEBUG
    func debugSpawnHotaru(_ count: Int) { debugPendingHotaru = count }

    /// Catch one hotaru as if it were touched (preview only).
    func debugCatchOne(now: Date) {
        guard let h = hotarus.first(where: { !$0.hasEscaped(at: now) }) else { return }
        _ = catchHotaru(at: h.position(at: now), now: now)
    }
    #endif

    func prune(now: Date) {
        embers.removeAll { $0.isDead(at: now) }
    }

    // MARK: Collecting

    var caughtCount: Int { collecting?.caughtCount ?? 0 }

    /// True once no hotaru remain on screen and every catch has landed in the bottle.
    func isCollectionFinished(now: Date) -> Bool {
        guard let c = collecting else { return false }
        hotarus.removeAll { $0.hasEscaped(at: now) }
        return hotarus.isEmpty && c.allLanded(now: now)
    }

    func beginCollecting(now: Date) {
        // A hotaru that was still forming at Yame completes immediately
        if pendingGather != nil {
            pendingGather = nil
            prune(now: now)
            if let g = gathering { hotarus.append(g.finish(now: now, size: canvasSize)) }
            gathering = Gathering(embers: embers, now: now, size: canvasSize)
            embers.removeAll()
        }
        if let g = gathering {
            hotarus.append(g.finish(now: now, size: canvasSize))
            gathering = nil
        }
        for i in hotarus.indices {
            hotarus[i].scheduleEscape(at: now.addingTimeInterval(.random(in: 4...5.5)))
        }
        collecting = Collecting(start: now, total: hotarus.count)
    }

    /// Catches the hotaru under `point`, if any. Generous hit area — it's a game, not a test.
    func catchHotaru(at point: CGPoint, now: Date) -> Bool {
        guard let c = collecting else { return false }
        let hits = hotarus.indices.filter { !hotarus[$0].hasEscaped(at: now) }.map { i -> (i: Int, d: CGFloat) in
            let p = hotarus[i].position(at: now)
            return (i, hypot(p.x - point.x, p.y - point.y))
        }
        guard let hit = hits.min(by: { $0.d < $1.d }),
              hit.d <= hotarus[hit.i].catchRadius else { return false }
        let h = hotarus.remove(at: hit.i)
        c.launch(from: h.position(at: now), radius: h.radius, now: now)
        return true
    }

    func step(now: Date, size: CGSize) {
        canvasSize = size
        #if DEBUG
        if debugPendingHotaru > 0, size != .zero {
            for i in 0..<debugPendingHotaru {
                let start = CGPoint(x: size.width * .random(in: 0.2...0.8), y: size.height * .random(in: 0.2...0.7))
                let mass = [300.0, 1500, 3500, 6500][i % 4]
                hotarus.append(Hotaru(born: now, start: start, mass: mass, canvas: size))
            }
            debugPendingHotaru = 0
        }
        #endif
        let dt = min(1.0 / 20, max(0, now.timeIntervalSince(lastStep ?? now)))
        lastStep = now
        for i in hotarus.indices {
            hotarus[i].step(now: now, dt: dt, bounds: size)
        }
        if let s = shards, now >= s.endDate { shards = nil }
        if collecting != nil { hotarus.removeAll { $0.hasEscaped(at: now) } }
        if let start = pendingGather, now >= start {
            pendingGather = nil
            if let g = gathering { hotarus.append(g.finish(now: now, size: size)) }
            prune(now: now)
            gathering = Gathering(embers: embers, now: now, size: size)
            embers.removeAll()
        }
        if let g = gathering {
            g.step(now: now)
            if g.isDone(now: now) {
                hotarus.append(g.finish(now: now, size: size))
                gathering = nil
            }
        }
    }

    func draw(in ctx: inout GraphicsContext, now: Date, size: CGSize) {
        collecting?.drawBackdrop(in: &ctx, now: now, size: size)
        let breathe = collecting?.breathe(now: now) ?? 0
        for hotaru in hotarus {
            hotaru.draw(in: &ctx, now: now, breathe: breathe)
        }
        collecting?.drawFlights(in: &ctx, now: now, size: size)
        shards?.draw(in: &ctx, now: now, grid: Self.pixelGrid)
        for ember in embers {
            ember.draw(in: &ctx, size: size, now: now, grid: Self.pixelGrid)
        }
        gathering?.draw(in: &ctx, now: now, grid: Self.pixelGrid)
    }
}

// MARK: - Ember

private struct Ember {
    let born: Date
    let lifetime: Double
    let origin: CGPoint        // unit coordinates (0...1)
    let burst: CGVector        // initial velocity, pt/s (decays with drag)
    let drift: CGVector        // steady velocity after the burst, pt/s
    let wobblePhase: Double
    let wobbleFreq: Double     // rad/s
    let blinkPhase: Double
    let blinkFreq: Double      // rad/s
    let size: CGFloat

    private static let drag = 2.5
    private static let wobbleAmpX: CGFloat = 14
    private static let wobbleAmpY: CGFloat = 6
    private static let upwardBias: CGFloat = 0.3   // fraction of burst speed added upward

    var deathDate: Date { born.addingTimeInterval(lifetime) }
    func isDead(at now: Date) -> Bool { now >= deathDate }

    /// `lifetime` is the burst's base lifetime; each ember varies ±10% around it.
    static func random(born: Date, lifetime: Double, origin: CGPoint? = nil) -> Ember {
        let origin = origin ?? CGPoint(x: .random(in: 0.05...0.95), y: .random(in: 0.1...0.9))
        // Push away from screen center, with some angular jitter
        let base = atan2(origin.y - 0.5, origin.x - 0.5)
        let angle = base + .random(in: -0.6...0.6)
        let dir = CGVector(dx: cos(angle), dy: sin(angle))
        let speed = CGFloat.random(in: 60...220)
        let driftOut = CGFloat.random(in: 10...24)
        let driftUp = CGFloat.random(in: 10...20)
        return Ember(
            born: born,
            lifetime: lifetime * .random(in: 0.9...1.1),
            origin: origin,
            burst: CGVector(dx: dir.dx * speed, dy: dir.dy * speed - speed * upwardBias),
            drift: CGVector(dx: dir.dx * driftOut, dy: dir.dy * driftOut - driftUp),
            wobblePhase: .random(in: 0...(2 * .pi)),
            wobbleFreq: .random(in: 1.2...2.8),
            blinkPhase: .random(in: 0...(2 * .pi)),
            blinkFreq: 2 * .pi / .random(in: 1.5...3.0),   // one blink every 1.5–3s
            size: [3, 4, 4, 6].randomElement()!
        )
    }

    /// Burst decays with drag, then steady outward/upward drift + wobble.
    func position(age: Double, canvas: CGSize) -> CGPoint {
        let decay = CGFloat((1 - exp(-Self.drag * age)) / Self.drag)
        let t = CGFloat(age)
        let x = origin.x * canvas.width + burst.dx * decay + drift.dx * t
            + Self.wobbleAmpX * CGFloat(sin(wobblePhase + wobbleFreq * age))
        let y = origin.y * canvas.height + burst.dy * decay + drift.dy * t
            + Self.wobbleAmpY * CGFloat(sin(wobblePhase * 1.7 + wobbleFreq * 0.7 * age))
        return CGPoint(x: x, y: y)
    }

    /// Slow blink (0.35–1.0) with a faint fast shimmer on top.
    func brightness(age: Double) -> Double {
        let blink = 0.675 + 0.325 * sin(blinkPhase + blinkFreq * age)
        let shimmer = 0.92 + 0.08 * sin(age * 18 + wobblePhase)
        return blink * shimmer
    }

    func draw(in ctx: inout GraphicsContext, size canvas: CGSize, now: Date, grid: CGFloat) {
        let age = now.timeIntervalSince(born)
        guard age >= 0, age < lifetime else { return }
        let life = age / lifetime
        let p = position(age: age, canvas: canvas)
        let fade = life < 0.55 ? 1 : 1 - (life - 0.55) / 0.45
        let color = EmberColor.at(life: life).color.opacity(max(0, fade * brightness(age: age)))
        drawPixel(in: &ctx, at: p, size: size, grid: grid, color: color)
    }
}

/// Square snapped to the pixel grid for the chunky look.
private func drawPixel(in ctx: inout GraphicsContext, at p: CGPoint, size: CGFloat,
                       grid: CGFloat, color: Color) {
    let px = (p.x / grid).rounded() * grid
    let py = (p.y / grid).rounded() * grid
    ctx.fill(Path(CGRect(x: px - size / 2, y: py - size / 2, width: size, height: size)),
             with: .color(color))
}

// MARK: - Colors

private struct EmberColor {
    var r, g, b: Double

    var color: Color { Color(red: r, green: g, blue: b) }

    func mixed(with other: EmberColor, _ f: Double) -> EmberColor {
        EmberColor(r: r + (other.r - r) * f, g: g + (other.g - g) * f, b: b + (other.b - b) * f)
    }

    static let hotaru = EmberColor(r: 0.85, g: 1.0, b: 0.25)   // highlighter lime

    /// Cools over life: pale gold → amber → orange-red → dark red.
    private static let stops: [(t: Double, c: EmberColor)] = [
        (0.0, EmberColor(r: 1.00, g: 0.95, b: 0.75)),
        (0.2, EmberColor(r: 1.00, g: 0.78, b: 0.35)),
        (0.5, EmberColor(r: 0.98, g: 0.45, b: 0.15)),
        (0.8, EmberColor(r: 0.75, g: 0.18, b: 0.08)),
        (1.0, EmberColor(r: 0.40, g: 0.08, b: 0.06)),
    ]

    static func at(life: Double) -> EmberColor {
        for i in 1..<stops.count where life <= stops[i].t {
            let a = stops[i - 1], b = stops[i]
            return a.c.mixed(with: b.c, (life - a.t) / (b.t - a.t))
        }
        return stops[stops.count - 1].c
    }
}

// MARK: - Gathering

/// Embers collapsing under gravity into one cluster that becomes a hotaru.
private final class Gathering {
    private struct Particle {
        var pos: CGPoint
        var vel: CGVector
        let mass: Double
        let size: CGFloat
        let color: EmberColor   // frozen at the ember's life when gathering began
        let alpha: Double
        let ember: Ember        // for blink timing
        let age: Double
    }

    private var particles: [Particle]
    private let seed: CGPoint
    private let start: Date
    private var lastStep: Date
    private var absorbedMass: Double = 0
    private var flash: Double = 0   // brief brighten on each absorb

    private static let g: Double = 2500          // gravitational constant (pt³/s² per mass)
    private static let softening: Double = 20    // pt; avoids singular close encounters
    private static let seedMass: Double = 3000
    private static let damping: Double = 1.4     // per second; lets orbits decay
    private static let maxSpeed: Double = 600    // pt/s
    private static let rampAfterSec = 2.0        // seed pull ramps up after this
    private static let timeoutSec = 4.5          // absorb any stragglers
    private static let densitySigma: Double = 70 // pt; neighborhood for finding the densest spot

    init(embers: [Ember], now: Date, size: CGSize) {
        start = now
        lastStep = now
        particles = embers.map { e in
            let age = now.timeIntervalSince(e.born)
            let p = e.position(age: age, canvas: size)
            let prev = e.position(age: max(0, age - 1.0 / 60), canvas: size)
            let life = age / e.lifetime
            let fade = life < 0.55 ? 1 : 1 - (life - 0.55) / 0.45
            return Particle(
                pos: p,
                vel: CGVector(dx: (p.x - prev.x) * 60, dy: (p.y - prev.y) * 60),
                mass: Double(e.size * e.size),
                size: e.size,
                color: EmberColor.at(life: life),
                alpha: max(0.4, fade),   // dim embers perk up as they're pulled in
                ember: e,
                age: age
            )
        }
        seed = Self.densestPoint(of: particles, in: size)
    }

    /// Kernel density estimate evaluated at each particle; O(n²) once.
    private static func densestPoint(of particles: [Particle], in size: CGSize) -> CGPoint {
        guard !particles.isEmpty else { return CGPoint(x: size.width / 2, y: size.height / 2) }
        let inv2s2 = 1 / (2 * densitySigma * densitySigma)
        var best = particles[0].pos
        var bestDensity = -1.0
        for a in particles {
            var density = 0.0
            for b in particles {
                let dx = Double(b.pos.x - a.pos.x), dy = Double(b.pos.y - a.pos.y)
                density += b.mass * exp(-(dx * dx + dy * dy) * inv2s2)
            }
            if density > bestDensity { bestDensity = density; best = a.pos }
        }
        // Keep the cluster fully on screen
        let margin: CGFloat = 40
        return CGPoint(x: min(max(best.x, margin), size.width - margin),
                       y: min(max(best.y, margin), size.height - margin))
    }

    var radius: CGFloat { Hotaru.radius(forMass: absorbedMass) }

    func isDone(now: Date) -> Bool {
        particles.isEmpty || now.timeIntervalSince(start) >= Self.timeoutSec
    }

    func step(now: Date) {
        let dt = min(1.0 / 30, now.timeIntervalSince(lastStep))
        lastStep = now
        guard dt > 0 else { return }
        let elapsed = now.timeIntervalSince(start)
        let n = particles.count
        let eps2 = Self.softening * Self.softening

        // Mutual gravity: each pair once
        var ax = [Double](repeating: 0, count: n)
        var ay = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let pi = particles[i]
            for j in (i + 1)..<max(i + 1, n) {
                let pj = particles[j]
                let dx = Double(pj.pos.x - pi.pos.x), dy = Double(pj.pos.y - pi.pos.y)
                let r2 = dx * dx + dy * dy + eps2
                let inv = Self.g / (r2 * r2.squareRoot())
                ax[i] += dx * inv * pj.mass; ay[i] += dy * inv * pj.mass
                ax[j] -= dx * inv * pi.mass; ay[j] -= dy * inv * pi.mass
            }
        }

        // Seed pull (heavier as it absorbs, and ramps up late so nothing lingers)
        let ramp = elapsed > Self.rampAfterSec ? 1 + 4 * (elapsed - Self.rampAfterSec) : 1
        let seedGM = Self.g * (Self.seedMass + absorbedMass) * ramp
        let damp = exp(-Self.damping * dt)
        let captureRadius = Double(radius) + 3
        var absorbed = 0.0

        particles = particles.indices.compactMap { i in
            var p = particles[i]
            let dx = Double(seed.x - p.pos.x), dy = Double(seed.y - p.pos.y)
            let dist2 = dx * dx + dy * dy
            if dist2 < captureRadius * captureRadius {
                absorbed += p.mass
                return nil
            }
            let r2 = dist2 + eps2
            let inv = seedGM / (r2 * r2.squareRoot())
            var vx = (Double(p.vel.dx) + (ax[i] + dx * inv) * dt) * damp
            var vy = (Double(p.vel.dy) + (ay[i] + dy * inv) * dt) * damp
            let speed = (vx * vx + vy * vy).squareRoot()
            if speed > Self.maxSpeed { vx *= Self.maxSpeed / speed; vy *= Self.maxSpeed / speed }
            p.vel = CGVector(dx: vx, dy: vy)
            p.pos.x += CGFloat(vx * dt)
            p.pos.y += CGFloat(vy * dt)
            return p
        }

        absorbedMass += absorbed
        flash = absorbed > 0 ? 1 : max(0, flash - dt * 4)
    }

    func draw(in ctx: inout GraphicsContext, now: Date, grid: CGFloat) {
        let elapsed = now.timeIntervalSince(start)
        for p in particles {
            // Shift toward hotaru color as the ember nears the seed
            let dist = hypot(p.pos.x - seed.x, p.pos.y - seed.y)
            let near = Double(max(0, 1 - dist / 140))
            let color = p.color.mixed(with: .hotaru, near)
            let alpha = p.alpha * p.ember.brightness(age: p.age + elapsed)
            drawPixel(in: &ctx, at: p.pos, size: p.size, grid: grid, color: color.color.opacity(alpha))
        }
        if absorbedMass > 0 {
            Hotaru.drawBody(in: &ctx, at: seed, radius: radius, opacity: 0.85 + 0.15 * flash)
        }
    }

    /// Absorb anything left and hand off to a wandering hotaru.
    func finish(now: Date, size: CGSize) -> Hotaru {
        absorbedMass += particles.reduce(0) { $0 + $1.mass }
        particles.removeAll()
        return Hotaru(born: now, start: seed, mass: absorbedMass, canvas: size)
    }
}

// MARK: - Hotaru

/// A formed firefly. Flies like one: short straight-ish flights with a little
/// flutter, sudden sharp turns every now and then, sometimes hovering in place.
/// Dimmed during the session so it isn't distracting.
private struct Hotaru {
    let born: Date
    let start: CGPoint
    let radius: CGFloat
    let phase: (x: Double, y: Double)
    let pulseFreq: Double

    // Flight state (stepped per frame)
    private var pos: CGPoint
    private var heading: Double
    private var speed: Double = 0
    private var targetSpeed: Double = 0      // hovers where it formed at first
    private var nextTurn: Double = 1.2       // seconds since born
    private let flutterPhase: Double
    // Sprite pose, eased per frame so turns read as motion
    private var facing: Double = 1           // -1 left … 1 right; passes through 0 = turning around
    private var tilt: Double = 0             // radians, nose up/down with the flight direction
    private var bank: Double = 0             // brief rock on a sudden turn, decays
    let blinkOffset: Double    // 0...1, so hotaru flash out of step
    private var escapeAt: Date?
    private var escapeDir = CGVector(dx: 0, dy: -1)

    private static let settleSec = 1.5   // stays lit this long after forming
    private static let escapeSec = 2.2   // drift off screen, fading
    private static let sessionPeak = 0.6 // dimmed during the session so it isn't distracting
    private static let glowRatio: CGFloat = 2.2
    private static let maxSwell: CGFloat = 1.7
    private static let cruiseSpeed: ClosedRange<Double> = 25...75   // pt/s
    private static let hoverChance = 0.2
    private static let flightSec: ClosedRange<Double> = 0.4...1.6   // between sudden turns
    private static let hoverSec: ClosedRange<Double> = 0.5...1.2
    private static let edgeMargin: CGFloat = 50
    private static let maxTilt = 14 * Double.pi / 180
    private static let turnBank = 9 * Double.pi / 180

    /// Touch anywhere inside the outer glow (at its largest) to catch, plus finger slop.
    var catchRadius: CGFloat { max(50, radius * Self.glowRatio * Self.maxSwell + 12) }

    /// Firefly flash: on for half the period (rounded swell up and down), fully dark for the rest.
    static func fireflyBlink(t: Double, period: Double, offset: Double) -> Double {
        let u = (t / period + offset).truncatingRemainder(dividingBy: 1)
        let on = 0.5
        guard u < on else { return 0 }
        return pow(sin(.pi * u / on), 0.7)
    }

    static func radius(forMass mass: Double) -> CGFloat {
        min(18, 4 + CGFloat(mass.squareRoot()) * 0.22)
    }

    init(born: Date, start: CGPoint, mass: Double, canvas: CGSize) {
        self.born = born
        self.start = start
        self.radius = Self.radius(forMass: mass)
        pos = start
        heading = .random(in: 0...(2 * .pi))
        flutterPhase = .random(in: 0...(2 * .pi))
        phase = (.random(in: 0...(2 * .pi)), .random(in: 0...(2 * .pi)))
        pulseFreq = 2 * .pi / .random(in: 2.5...4.0)
        blinkOffset = .random(in: 0...1)
    }

    /// 0 → 1 over the first moments after forming (used to keep it lit at first).
    private func settle(_ t: Double) -> CGFloat {
        let s = CGFloat(min(1, t / Self.settleSec))
        return s * s * (3 - 2 * s)
    }

    /// Advance the flight by `dt`. Called once per frame.
    mutating func step(now: Date, dt: Double, bounds: CGSize) {
        let t = now.timeIntervalSince(born)
        let center = CGPoint(x: bounds.width / 2, y: bounds.height / 2)
        let m = Self.edgeMargin
        let nearEdge = pos.x < m || pos.x > bounds.width - m || pos.y < m * 2 || pos.y > bounds.height - m * 2
        let headingOut = cos(heading) * Double(center.x - pos.x) + sin(heading) * Double(center.y - pos.y) < 0

        if t >= nextTurn || (nearEdge && headingOut) {
            if nearEdge {
                heading = atan2(Double(center.y - pos.y), Double(center.x - pos.x)) + .random(in: -0.6...0.6)
            } else {
                // Sudden turn: 60–150° either way
                heading += (Bool.random() ? 1 : -1) * .random(in: 1.05...2.6)
            }
            bank = (Bool.random() ? 1 : -1) * Self.turnBank
            if !nearEdge && Double.random(in: 0...1) < Self.hoverChance {
                targetSpeed = .random(in: 0...8)
                nextTurn = t + .random(in: Self.hoverSec)
            } else {
                targetSpeed = .random(in: Self.cruiseSpeed)
                nextTurn = t + .random(in: Self.flightSec)
            }
        }

        speed += (targetSpeed - speed) * min(1, dt * 8)          // reaches new speed in ~0.15s
        let h = heading + 0.35 * sin(flutterPhase + t * 3.1)     // slight flutter
        pos.x = min(max(pos.x + CGFloat(cos(h) * speed * dt), 0), bounds.width)
        pos.y = min(max(pos.y + CGFloat(sin(h) * speed * dt), 0), bounds.height)

        // Pose: turn around when the left/right direction changes (ignore near-vertical
        // flight so it doesn't flicker), tip the nose with the climb, settle when hovering.
        let moving = min(1, speed / 20)
        if abs(cos(h)) > 0.25 {
            let target: Double = cos(h) < 0 ? -1 : 1
            facing += (target - facing) * min(1, dt * 14)            // ~0.15 s to turn around
        }
        let side: Double = facing < 0 ? -1 : 1
        let targetTilt = sin(h) * Self.maxTilt * side * moving        // screen y is down: climbing = nose up
        tilt += (targetTilt - tilt) * min(1, dt * 8)
        bank *= exp(-dt * 6)
    }

    func position(at now: Date) -> CGPoint {
        var p = pos
        // Escaping: accelerate away (≈ 300pt by the end)
        let e = CGFloat(escapeProgress(at: now))
        p.x += escapeDir.dx * 300 * e * e
        p.y += escapeDir.dy * 300 * e * e
        return p
    }

    /// Leave away from screen center, biased upward.
    mutating func scheduleEscape(at date: Date) {
        escapeAt = date
        let angle = -Double.pi / 2 + .random(in: -0.9...0.9)
        escapeDir = CGVector(dx: cos(angle), dy: sin(angle))
    }

    private func escapeProgress(at now: Date) -> Double {
        guard let at = escapeAt else { return 0 }
        return min(1, max(0, now.timeIntervalSince(at) / Self.escapeSec))
    }

    func hasEscaped(at now: Date) -> Bool { escapeProgress(at: now) >= 1 }

    /// `breathe` 0 = dimmed session look, 1 = collection look (full brightness, swelling glow).
    /// Blinks fully on and off like a firefly, still moving while dark.
    func draw(in ctx: inout GraphicsContext, now: Date, breathe: Double) {
        let t = now.timeIntervalSince(born)
        let k = Double(settle(t))
        let blink = Self.fireflyBlink(t: t, period: 2 * .pi / pulseFreq, offset: blinkOffset)
        let level = blink + (1 - blink) * (1 - k)          // stays lit while it first forms
        let peak = Self.sessionPeak + (1 - Self.sessionPeak) * breathe
        let formedPeak = 0.85 + (peak - 0.85) * k
        let escape = escapeProgress(at: now)
        let opacity = formedPeak * level * (1 - escape)
        let swell = 1 + CGFloat(breathe) * (0.35 + 0.35 * CGFloat(sin(pulseFreq * 0.7 * t + phase.x)))
        Self.drawBody(in: &ctx, at: position(at: now), radius: radius, opacity: opacity,
                      glowScale: swell, glowBoost: breathe,
                      facing: CGFloat(facing), rotation: .radians(tilt + bank))
    }

    /// Pixel size of the hotaru art (art/hotaruSprite.png).
    static let spritePixels: CGFloat = 32
    /// One art pixel per screen pixel on a 3× screen; sharp sizes are whole multiples of this.
    static let crispStep = spritePixels / 3

    /// Nearest sharp size to `approx` (21.33, 32, 42.67 pt …), never below `minSide`.
    static func crispSide(_ approx: CGFloat, min minSide: CGFloat = crispStep * 2) -> CGFloat {
        max(minSide, (approx / crispStep).rounded() * crispStep)
    }

    /// Glow (code) + the hotaru sprite (art). `side` defaults to the sharp size
    /// matching `radius`; pass an exact side for things that shrink in motion.
    /// `facing` mirrors the sprite (−1 = facing left; values between are mid-turn),
    /// `rotation` tips it with the flight direction.
    static func drawBody(in ctx: inout GraphicsContext, at p: CGPoint, radius r: CGFloat, opacity: Double,
                         glowScale: CGFloat = 1, glowBoost: Double = 0,
                         side: CGFloat? = nil, facing: CGFloat = 1, rotation: Angle = .zero) {
        guard opacity > 0.001 else { return }
        // Soft glow: bright at the body, fading to nothing at the edge
        let glow = r * glowRatio * glowScale * 1.3
        let lime = EmberColor.hotaru.color
        let core = opacity * (0.35 + 0.2 * glowBoost)
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - glow, y: p.y - glow, width: glow * 2, height: glow * 2)),
                 with: .radialGradient(Gradient(stops: [
                    .init(color: lime.opacity(core), location: 0),
                    .init(color: lime.opacity(core * 0.35), location: 0.45),
                    .init(color: lime.opacity(0), location: 1),
                 ]), center: p, startRadius: 0, endRadius: glow))

        let s = side ?? crispSide(r * 2.4)
        // Land on whole screen pixels (3×) so art pixels don't straddle device pixels
        let cx = (p.x * 3).rounded() / 3
        let cy = (p.y * 3).rounded() / 3
        var c = ctx
        c.opacity = opacity
        c.translateBy(x: cx, y: cy)
        if rotation != .zero { c.rotate(by: rotation) }
        // facing -1…1: mirrored around the vertical axis; in between it's mid-turn
        let fx = abs(facing) < 0.08 ? (facing < 0 ? -0.08 : 0.08) : facing
        c.scaleBy(x: fx, y: 1)
        c.draw(c.resolve(Image("hotaruSprite").interpolation(.none)),
               in: CGRect(x: -s / 2, y: -s / 2, width: s, height: s))
    }
}

// MARK: - Collecting

/// End-of-session catch: dim backdrop, a bottle (placeholder rectangle), and
/// hotaru flying into it as they're touched.
private final class Collecting {
    private struct Flight {
        let from: CGPoint
        let radius: CGFloat
        let start: Date
        let mouthOffset: CGFloat   // where along the bottle mouth it enters (-1...1)
        let rest: CGPoint          // resting spot inside the bottle, unit coords
        let blinkPhase: Double
    }

    static let flightSec = 1.1
    private static let dimSec = 1.0
    /// The bottle art at ~84 pt wide, a whole number of screen pixels per art pixel (sharp).
    private static let bottleSize: CGSize = {
        let art = UIImage(named: "bottleSprite")?.size ?? CGSize(width: 10, height: 14)
        let perPixel = (84 * 3 / art.width).rounded(.down) / 3
        return CGSize(width: art.width * perPixel, height: art.height * perPixel)
    }()
    private static let bottleBottomMargin: CGFloat = 90
    private static let mouthPortion = 0.75   // of the flight spent arcing to the mouth

    let start: Date
    let total: Int
    private var flights: [Flight] = []

    init(start: Date, total: Int) {
        self.start = start
        self.total = total
    }

    func launch(from p: CGPoint, radius: CGFloat, now: Date) {
        flights.append(Flight(
            from: p, radius: radius, start: now,
            mouthOffset: .random(in: -0.5...0.5),
            rest: CGPoint(x: .random(in: 0.15...0.85), y: .random(in: 0.55...0.92)),
            blinkPhase: .random(in: 0...(2 * .pi))
        ))
    }

    /// 0 → 1 as the collection scene fades in.
    func breathe(now: Date) -> Double {
        min(1, now.timeIntervalSince(start) / Self.dimSec)
    }

    private func bottle(in size: CGSize) -> CGRect {
        let b = Self.bottleSize
        return CGRect(x: (size.width - b.width) / 2,
                      y: size.height - Self.bottleBottomMargin - b.height,
                      width: b.width, height: b.height)
    }

    var caughtCount: Int { flights.count }

    func allLanded(now: Date) -> Bool {
        flights.allSatisfy { now.timeIntervalSince($0.start) >= Self.flightSec }
    }

    private func arrivedCount(now: Date) -> Int {
        flights.filter { now.timeIntervalSince($0.start) >= Self.flightSec }.count
    }

    func drawBackdrop(in ctx: inout GraphicsContext, now: Date, size: CGSize) {
        let fadeIn = breathe(now: now)
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(0.8 * fadeIn)))

        let rect = bottle(in: size)
        let arrived = arrivedCount(now: now)
        let lastLanding = flights.map { $0.start.addingTimeInterval(Self.flightSec) }
            .filter { $0 <= now }.max()
        let flash = lastLanding.map { max(0, 1 - now.timeIntervalSince($0) / 0.5) } ?? 0

        // The bottle (art), with one light per caught hotaru swarming inside;
        // when every hotaru is in, the glass fills and the lights pulse together
        var glassCtx = ctx
        glassCtx.opacity = fadeIn
        glassCtx.draw(glassCtx.resolve(Image("bottleSprite").interpolation(.none)), in: rect)
        let i = BottleArt.interior
        let glass = CGRect(x: rect.minX + i.minX * rect.width, y: rect.minY + i.minY * rect.height,
                           width: i.width * rect.width, height: i.height * rect.height)
        BottleArt.drawLights(in: &ctx, glass: glass, count: arrived, capacity: max(total, 1),
                             time: now.timeIntervalSince(start), boost: flash)

        // Count beside the bottle — hidden until the first catch lands, pops on each landing
        if arrived > 0 {
            let scale = 1 + 0.35 * flash
            var text = ctx.resolve(Text("× \(arrived)")
                .font(.pixelify(size: 22 * scale, weight: .bold)))
            text.shading = .color(EmberColor.hotaru.color.opacity(0.75 + 0.25 * flash))
            let anchor = CGPoint(x: rect.maxX + 16, y: rect.maxY - 14)
            Hotaru.drawBody(in: &ctx, at: CGPoint(x: anchor.x + 6, y: anchor.y), radius: 5, opacity: 0.9,
                            side: Hotaru.crispStep * 2)
            ctx.draw(text, at: CGPoint(x: anchor.x + 18, y: anchor.y), anchor: .leading)
        }
    }

    /// Arc up and away (shrinking, as if receding), then drop in through the mouth.
    func drawFlights(in ctx: inout GraphicsContext, now: Date, size: CGSize) {
        let rect = bottle(in: size)
        for f in flights {
            let t = now.timeIntervalSince(f.start) / Self.flightSec
            guard t < 1 else { continue }
            let mouth = CGPoint(x: rect.midX + f.mouthOffset * rect.width / 2, y: rect.minY)
            let p: CGPoint
            let scale: CGFloat
            if t < Self.mouthPortion {
                let u = CGFloat(easeInOut(t / Self.mouthPortion))
                let control = CGPoint(x: (f.from.x + mouth.x) / 2,
                                      y: min(f.from.y, mouth.y) - 180)
                p = quadBezier(f.from, control, mouth, u)
                scale = 1 - 0.7 * u
            } else {
                let u = CGFloat((t - Self.mouthPortion) / (1 - Self.mouthPortion))
                let rest = CGPoint(x: rect.minX + rect.width * f.rest.x,
                                   y: rect.minY + rect.height * f.rest.y)
                p = CGPoint(x: mouth.x + (rest.x - mouth.x) * u, y: mouth.y + (rest.y - mouth.y) * u)
                scale = 0.3
            }
            let r = max(3, f.radius * scale)
            let side = max(Hotaru.crispStep, Hotaru.crispSide(f.radius * 2.4) * scale)
            Hotaru.drawBody(in: &ctx, at: p, radius: r, opacity: 1, glowScale: 1.3, glowBoost: 1, side: side)
        }
    }

    private func easeInOut(_ t: Double) -> Double { t * t * (3 - 2 * t) }

    private func quadBezier(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        let m = 1 - t
        return CGPoint(x: m * m * a.x + 2 * m * t * c.x + t * t * b.x,
                       y: m * m * a.y + 2 * m * t * c.y + t * t * b.y)
    }
}

// MARK: - Shatter

/// The lit screen bursting into glitter. The screen is pixelized into 12pt tiles,
/// loosely grouped into small clusters (dense near the impact). The burst spreads
/// from the strike point; clusters fly out, then come apart into individual
/// sparkles that slow, float, twinkle near-white, and shrink as they fade.
/// Drawn additively so overlapping sparkles read as light, not solid pieces.
/// Burst speed scales with strike intensity (peak acceleration).
/// Flat arrays (~2.3k tiles), drawn as a handful of batched paths per frame.
private final class Shatter {
    static let tile: CGFloat = 12
    private static let clusterCount = 160
    private static let nearFraction = 0.6      // of clusters bunched around the impact
    private static let holdSec = 0.03          // pixelized flash before it bursts
    private static let waveSpeed = 3200.0      // pt/s the burst spreads from the impact
    private static let drag = 2.2              // sparkles slow down and hang
    private static let gravity = 160.0         // pt/s², a gentle settle
    private static let spread: ClosedRange<Float> = 30...110   // pt/s each sparkle drifts off its cluster
    private static let minSize: Float = 3      // sparkles shrink to this as they fade
    private static let alphaSteps = 4
    private static let burstScale: ClosedRange<Float> = 0.35...1.6   // speed multiplier, soft → hard strike

    /// Warm light shades; the last one is the near-white twinkle.
    private static let shades: [Color] = [
        Color(red: 1.00, green: 0.62, blue: 0.30),
        Color(red: 1.00, green: 0.72, blue: 0.38),
        Color(red: 1.00, green: 0.80, blue: 0.50),
        Color(red: 1.00, green: 0.88, blue: 0.64),
        Color(red: 1.00, green: 0.95, blue: 0.82),
        Color(red: 1.00, green: 1.00, blue: 0.95),
    ]
    private static let twinkleShade = shades.count - 1

    let start: Date
    let endDate: Date
    private let alpha: Double
    private let bottom: Float

    // Per tile
    private var x0: [Float] = [], y0: [Float] = []
    private var clusterOf: [Int] = []
    private var dvx: [Float] = [], dvy: [Float] = []   // drift away from the cluster
    private var shade: [Int] = []
    private var twinkleRate: [Float] = [], twinklePhase: [Float] = []
    private var alive: [Bool] = []

    // Per cluster
    private var vx: [Float] = [], vy: [Float] = []
    private var delay: [Float] = [], life: [Float] = []

    init(start: Date, size: CGSize, alpha: Double, intensity: Double) {
        self.start = start
        self.alpha = alpha
        let r = Self.burstScale
        let power = r.lowerBound + (r.upperBound - r.lowerBound) * Float(min(1, max(0, intensity)))
        bottom = Float(size.height) + Float(Self.tile)
        let t = Self.tile
        let cols = Int((size.width / t).rounded(.up))
        let rows = Int((size.height / t).rounded(.up))
        let w = Float(size.width), h = Float(size.height)
        // Strike lands a little above center (where a men cut meets the screen)
        let cx = w * 0.5, cy = h * 0.38
        let maxR = (max(cx, w - cx) * max(cx, w - cx) + max(cy, h - cy) * max(cy, h - cy)).squareRoot()

        // Cluster seeds: dense around the impact, sparse elsewhere
        var seeds: [(x: Float, y: Float)] = [(cx, cy)]
        for k in 1..<Self.clusterCount {
            if Double(k) < Double(Self.clusterCount) * Self.nearFraction {
                let rr = maxR * pow(Float.random(in: 0...1), 2.0)
                let a = Float.random(in: 0...(2 * .pi))
                seeds.append((cx + cos(a) * rr, cy + sin(a) * rr))
            } else {
                seeds.append((.random(in: 0...w), .random(in: 0...h)))
            }
        }

        // Assign tiles to the nearest seed; give each its own drift and twinkle
        let n = cols * rows
        x0.reserveCapacity(n); y0.reserveCapacity(n); clusterOf.reserveCapacity(n)
        var sumX = [Float](repeating: 0, count: seeds.count)
        var sumY = [Float](repeating: 0, count: seeds.count)
        var tiles = [Float](repeating: 0, count: seeds.count)
        for row in 0..<rows {
            for c in 0..<cols {
                let px = Float(CGFloat(c) * t + t / 2), py = Float(CGFloat(row) * t + t / 2)
                var best = 0
                var bestD = Float.greatestFiniteMagnitude
                for (j, sd) in seeds.enumerated() {
                    let dx = px - sd.x, dy = py - sd.y
                    let d = dx * dx + dy * dy
                    if d < bestD { bestD = d; best = j }
                }
                x0.append(px); y0.append(py); clusterOf.append(best)
                sumX[best] += px; sumY[best] += py; tiles[best] += 1
                let a = Float.random(in: 0...(2 * .pi)), sp = Float.random(in: Self.spread)
                dvx.append(cos(a) * sp); dvy.append(sin(a) * sp)
                shade.append(Int.random(in: 0..<Self.twinkleShade))
                twinkleRate.append(.random(in: 5...14))
                twinklePhase.append(.random(in: 0...(2 * .pi)))
            }
        }
        alive = Array(repeating: true, count: n)

        // Cluster motion from its centroid's distance to the impact
        var maxEnd: Float = 0
        for j in seeds.indices {
            let mx = tiles[j] > 0 ? sumX[j] / tiles[j] : seeds[j].x
            let my = tiles[j] > 0 ? sumY[j] / tiles[j] : seeds[j].y
            let dx = mx - cx, dy = my - cy
            let d = (dx * dx + dy * dy).squareRoot()
            let near = 1 - min(1, d / maxR).squareRoot()        // 1 at impact → 0 far
            let angle = (d < 1 ? Float.random(in: 0...(2 * .pi)) : atan2(dy, dx)) + .random(in: -0.35...0.35)
            let speed = (150 + 900 * near) * power * .random(in: 0.8...1.2)
            vx.append(cos(angle) * speed)
            vy.append(sin(angle) * speed - Float.random(in: 0...160) * power)   // light lifts a little
            let dl = Float(Self.holdSec) + d / Float(Self.waveSpeed)
            let lf = Float.random(in: 0.8...1.4)
            delay.append(dl); life.append(lf)
            maxEnd = max(maxEnd, dl + lf)
        }
        endDate = start.addingTimeInterval(Double(maxEnd))
    }

    /// Remove `count` random tiles and return their centers — they live on as embers.
    func takeSurvivors(_ count: Int) -> [CGPoint] {
        let picks = alive.indices.shuffled().prefix(count)
        return picks.map { i in
            alive[i] = false
            return CGPoint(x: CGFloat(x0[i]), y: CGFloat(y0[i]))
        }
    }

    func draw(in ctx: inout GraphicsContext, now: Date, grid: CGFloat) {
        let t0 = Float(now.timeIntervalSince(start))
        let steps = Self.alphaSteps
        var paths = Array(repeating: Path(), count: Self.shades.count * steps)
        let k = Float(Self.drag), g = Float(Self.gravity)
        let full = Float(Self.tile), snap = Float(grid)

        for i in x0.indices where alive[i] {
            let c = clusterOf[i]
            let t = t0 - delay[c]
            let x: Float, y: Float, fade: Float, size: Float, sh: Int
            if t < 0 {
                // Not reached by the burst yet: still a lit pixel in place
                x = x0[i]; y = y0[i]; fade = 1; size = full; sh = shade[i]
            } else {
                guard t < life[c] else { continue }
                let decay = (1 - exp(-k * t)) / k
                let p = t / life[c]
                // Cluster carries the tile out; its own drift pulls it free over time
                x = x0[i] + vx[c] * decay + dvx[i] * t
                y = y0[i] + vy[c] * decay + dvy[i] * t + 0.5 * g * t * t
                guard y < bottom else { continue }
                fade = p < 0.45 ? 1 : 1 - (p - 0.45) / 0.55
                size = full - (full - Self.minSize) * min(1, p * 1.4)
                sh = sin(twinklePhase[i] + twinkleRate[i] * t) > 0.8 ? Self.twinkleShade : shade[i]
            }
            let step = min(steps - 1, Int(fade * Float(steps)))
            let sx = (x / snap).rounded() * snap, sy = (y / snap).rounded() * snap
            let half = ((size / 2) / (snap / 2)).rounded() * (snap / 2)
            paths[sh * steps + step].addRect(CGRect(
                x: CGFloat(sx - half), y: CGFloat(sy - half),
                width: CGFloat(2 * half), height: CGFloat(2 * half)))
        }

        var layer = ctx
        layer.blendMode = .plusLighter   // overlapping sparkles add up like light
        for (j, path) in paths.enumerated() where !path.isEmpty {
            let step = j % steps
            layer.fill(path, with: .color(Self.shades[j / steps]
                .opacity(alpha * Double(step + 1) / Double(steps))))
        }
    }
}

#if DEBUG
/// -hotaruPreview: a few hotaru of different sizes flying (session look), then the
/// catch-scene look after 3 s — for checking the hotaru art without playing a session.
struct HotaruPreviewView: View {
    @State private var collecting = false

    var body: some View {
        ZStack {
            Color(red: 0.06, green: 0.08, blue: 0.1).ignoresSafeArea()
            CueLightEmberView(lightTrigger: 0, scatterTrigger: 0, shatterTrigger: 0,
                              hotaruTrigger: 0, fadeSec: 2, isCollecting: collecting, debugHotaru: 6,
                              debugAutoCatch: ProcessInfo.processInfo.arguments.contains("-autoCatch"))
        }
        .task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            collecting = true
        }
    }
}
#endif
