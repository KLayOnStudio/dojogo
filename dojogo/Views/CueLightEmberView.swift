// CueLightEmberView.swift
// DojoGo - Warm cue light that scatters into embers, which gather into hotaru
//
// Driven by three counters on CueManager:
//   lightTrigger   — Men! cue fired: light snaps on, then dims over fadeSec
//   scatterTrigger — swing landed inside the cue window: light breaks into embers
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
    let hotaruTrigger: Int
    let fadeSec: Double
    var isCollecting: Bool = false
    var onAllCollected: (_ caught: Int) -> Void = { _ in }

    @State private var lightStart: Date?
    @State private var scatterStart: Date?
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
        guard let start = lightStart else { return 0 }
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
    private var canvasSize: CGSize = .zero

    private static let maxEmbers = 400
    private static let lifetimeCues = 1.6   // ember lifetime in cue intervals
    private static let pixelGrid: CGFloat = 2

    /// When the field will have nothing left to animate (.distantFuture if a hotaru is alive).
    var quietDate: Date {
        if !hotarus.isEmpty || gathering != nil || pendingGather != nil || collecting != nil {
            return .distantFuture
        }
        return embers.map(\.deathDate).max() ?? .distantPast
    }

    func scatter(now: Date, lightLevel: Double, cueIntervalSec: Double) {
        let count = 24 + Int(40 * lightLevel)
        let lifetime = min(max(cueIntervalSec * Self.lifetimeCues, 5), 16)
        prune(now: now)
        embers = Array((embers + (0..<count).map { _ in Ember.random(born: now, lifetime: lifetime) })
            .suffix(Self.maxEmbers))
    }

    func requestGather(at date: Date) {
        pendingGather = date
    }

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
              hit.d <= max(44, hotarus[hit.i].radius * 3) else { return false }
        let h = hotarus.remove(at: hit.i)
        c.launch(from: h.position(at: now), radius: h.radius, now: now)
        return true
    }

    func step(now: Date, size: CGSize) {
        canvasSize = size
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
    static func random(born: Date, lifetime: Double) -> Ember {
        let origin = CGPoint(x: .random(in: 0.05...0.95), y: .random(in: 0.1...0.9))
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

/// A formed firefly: drifts on a slow looping path, dimmed so it isn't distracting.
private struct Hotaru {
    let born: Date
    let start: CGPoint
    let radius: CGFloat
    let home: CGPoint
    let amp: CGVector
    let freq: (x: Double, y: Double)
    let phase: (x: Double, y: Double)
    let pulseFreq: Double
    private var escapeAt: Date?
    private var escapeDir = CGVector(dx: 0, dy: -1)

    private static let settleSec = 1.5
    private static let escapeSec = 2.2   // drift off screen, fading   // eases from the cluster spot onto its wander path
    private static let restOpacity = 0.5

    static func radius(forMass mass: Double) -> CGFloat {
        min(18, 4 + CGFloat(mass.squareRoot()) * 0.22)
    }

    init(born: Date, start: CGPoint, mass: Double, canvas: CGSize) {
        self.born = born
        self.start = start
        self.radius = Self.radius(forMass: mass)
        amp = CGVector(dx: .random(in: 50...90), dy: .random(in: 40...80))
        // Keep the whole loop on screen
        let mx = amp.dx + 24, my = amp.dy + 60
        home = CGPoint(x: min(max(start.x, mx), max(mx, canvas.width - mx)),
                       y: min(max(start.y, my), max(my, canvas.height - my)))
        freq = (.random(in: 0.15...0.3), .random(in: 0.2...0.4))
        phase = (.random(in: 0...(2 * .pi)), .random(in: 0...(2 * .pi)))
        pulseFreq = 2 * .pi / .random(in: 2.5...4.0)
    }

    /// Smoothstep from the formation point onto the wander path.
    private func settle(_ t: Double) -> CGFloat {
        let s = CGFloat(min(1, t / Self.settleSec))
        return s * s * (3 - 2 * s)
    }

    func position(at now: Date) -> CGPoint {
        let t = now.timeIntervalSince(born)
        let wander = CGPoint(x: home.x + amp.dx * CGFloat(sin(phase.x + freq.x * t)),
                             y: home.y + amp.dy * CGFloat(sin(phase.y + freq.y * t)))
        let k = settle(t)
        var p = CGPoint(x: start.x + (wander.x - start.x) * k, y: start.y + (wander.y - start.y) * k)
        // Escaping: accelerate away (≈ 300pt by the end)
        let e = CGFloat(escapeProgress(at: now))
        p.x += escapeDir.dx * 300 * e * e
        p.y += escapeDir.dy * 300 * e * e
        return p
    }

    /// Leave away from screen center, biased upward.
    mutating func scheduleEscape(at date: Date) {
        escapeAt = date
        let angle = atan2(home.y - start.y, home.x - start.x) * 0.3 - .pi / 2 + .random(in: -0.8...0.8)
        escapeDir = CGVector(dx: cos(angle), dy: sin(angle))
    }

    private func escapeProgress(at now: Date) -> Double {
        guard let at = escapeAt else { return 0 }
        return min(1, max(0, now.timeIntervalSince(at) / Self.escapeSec))
    }

    func hasEscaped(at now: Date) -> Bool { escapeProgress(at: now) >= 1 }

    /// `breathe` 0 = dimmed session look, 1 = collection look (brighter pulse, swelling glow).
    func draw(in ctx: inout GraphicsContext, now: Date, breathe: Double) {
        let t = now.timeIntervalSince(born)
        let k = Double(settle(t))
        let pulse = sin(pulseFreq * t)
        let rest = Self.restOpacity * (0.75 + 0.25 * pulse)
        let dimmed = 0.85 + (rest - 0.85) * k
        let lit = 0.75 + 0.25 * pulse
        let escape = escapeProgress(at: now)
        let opacity = (dimmed + (lit - dimmed) * breathe) * (1 - escape)
        let swell = 1 + CGFloat(breathe) * (0.35 + 0.35 * CGFloat(sin(pulseFreq * 0.7 * t + phase.x)))
        Self.drawBody(in: &ctx, at: position(at: now), radius: radius, opacity: opacity,
                      glowScale: swell, glowBoost: breathe)
    }

    static func drawBody(in ctx: inout GraphicsContext, at p: CGPoint, radius r: CGFloat, opacity: Double,
                         glowScale: CGFloat = 1, glowBoost: Double = 0) {
        let glow = r * 2.2 * glowScale
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - glow, y: p.y - glow, width: glow * 2, height: glow * 2)),
                 with: .color(EmberColor.hotaru.color.opacity(opacity * (0.18 + 0.1 * glowBoost))))
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                 with: .color(EmberColor.hotaru.color.opacity(opacity)))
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
    private static let bottleSize = CGSize(width: 84, height: 130)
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

        // Glass
        ctx.fill(Path(rect), with: .color(.white.opacity(0.05 * fadeIn)))

        // Fill rises with each catch
        if total > 0, arrived > 0 {
            let h = rect.height * 0.85 * CGFloat(arrived) / CGFloat(total)
            let fill = CGRect(x: rect.minX, y: rect.maxY - h, width: rect.width, height: h)
            ctx.fill(Path(fill), with: .color(EmberColor.hotaru.color.opacity(0.18 + 0.25 * flash)))
        }

        // Caught hotaru resting inside, blinking
        let t = now.timeIntervalSince(start)
        for f in flights where now.timeIntervalSince(f.start) >= Self.flightSec {
            let p = CGPoint(x: rect.minX + rect.width * f.rest.x, y: rect.minY + rect.height * f.rest.y)
            let o = 0.55 + 0.35 * sin(f.blinkPhase + t * 1.8)
            Hotaru.drawBody(in: &ctx, at: p, radius: 3, opacity: o)
        }

        ctx.stroke(Path(rect), with: .color(.white.opacity(0.35 * fadeIn)), lineWidth: 2)

        // Count beside the bottle — hidden until the first catch lands, pops on each landing
        if arrived > 0 {
            let scale = 1 + 0.35 * flash
            var text = ctx.resolve(Text("× \(arrived)")
                .font(.pixelify(size: 22 * scale, weight: .bold)))
            text.shading = .color(EmberColor.hotaru.color.opacity(0.75 + 0.25 * flash))
            let anchor = CGPoint(x: rect.maxX + 16, y: rect.maxY - 14)
            Hotaru.drawBody(in: &ctx, at: CGPoint(x: anchor.x + 6, y: anchor.y), radius: 5, opacity: 0.9)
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
            Hotaru.drawBody(in: &ctx, at: p, radius: r, opacity: 1, glowScale: 1.3, glowBoost: 1)
        }
    }

    private func easeInOut(_ t: Double) -> Double { t * t * (3 - 2 * t) }

    private func quadBezier(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        let m = 1 - t
        return CGPoint(x: m * m * a.x + 2 * m * t * c.x + t * t * b.x,
                       y: m * m * a.y + 2 * m * t * c.y + t * t * b.y)
    }
}
