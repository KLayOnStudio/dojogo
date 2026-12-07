// WorldViews.swift
// DojoGo - The sea between islands: camera, ocean, darkness, boats, and the sail
//
// The map screen is a "world" laid out in screen-size units (see WorldLayout).
// A WorldCamera picks the zoom and the world point at the center of the screen;
// MainMapView applies it to the whole world layer while the top bar and
// navigation stay fixed. Unexplored sea is dark; the route north is lit.

import SwiftUI

// MARK: - Camera

struct WorldCamera: Equatable {
    var scale: CGFloat
    var center: CGPoint   // world point (screen units) shown at the middle of the screen

    static let home = WorldCamera(scale: 1, center: CGPoint(x: 0.5, y: 0.5))
    static let north = WorldCamera(scale: 1, center: CGPoint(x: 0.5, y: 0.5 + WorldLayout.northIslandOffsetY))
    static func at(_ island: Island) -> WorldCamera { island == .home ? .home : .north }

    /// How far a voyage zooms out.
    static let voyageScale: CGFloat = 0.6
    /// Zoomed out over the north island (whole island in view, the boat near its
    /// south port): where a voyage north ends, and where you wait at the mist.
    static let northArrival = WorldCamera(scale: voyageScale, center: CGPoint(x: 0.5, y: -0.70))
    /// Zoomed out over the home island's north shore: where a voyage home ends.
    static let homeArrival = WorldCamera(scale: voyageScale, center: CGPoint(x: 0.5, y: 0.45))

    /// A camera at `scale` that shows world point `p` at height `screenY`
    /// (0 = top of the screen, 1 = bottom), horizontally centered.
    static func pinning(_ p: CGPoint, atScreenY screenY: CGFloat, scale: CGFloat) -> WorldCamera {
        WorldCamera(scale: scale, center: CGPoint(x: 0.5, y: p.y + (0.5 - screenY) / scale))
    }

    func interpolated(to other: WorldCamera, _ t: CGFloat) -> WorldCamera {
        WorldCamera(scale: scale + (other.scale - scale) * t,
                    center: CGPoint(x: center.x + (other.center.x - center.x) * t,
                                    y: center.y + (other.center.y - center.y) * t))
    }

    /// Offset to apply after a center-anchored scaleEffect of a screen-sized world layer.
    func offset(in size: CGSize) -> CGSize {
        CGSize(width: (0.5 - center.x) * size.width * scale,
               height: (0.5 - center.y) * size.height * scale)
    }
}

// MARK: - Ocean

/// World-space sea around the island maps: the maps' deep-water color with
/// sparse darker pixels, at the same pixel size as the map art.
struct WorldOceanView: View {
    let screen: CGSize

    static let deep = Color(red: 0x4A / 255, green: 0x68 / 255, blue: 0x70 / 255)
    private static let speck = Color(red: 0x46 / 255, green: 0x63 / 255, blue: 0x6B / 255)

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Self.deep))
            let cell = screen.height / 96       // map art: 96 pixels tall, filling the screen height
            let cols = Int(size.width / cell) + 1, rows = Int(size.height / cell) + 1
            var specks = Path()
            for r in 0..<rows {
                for c in 0..<cols where (c &* 73_856_093 ^ r &* 19_349_663) % 100 < 8 {
                    specks.addRect(CGRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell))
                }
            }
            ctx.fill(specks, with: .color(Self.speck))
        }
        .allowsHitTesting(false)
    }
}

/// Darkness over uncharted waters, the north island included. Lit: the home
/// island; the kobune's lantern, a pool of light that travels with the boat
/// (`boatLight`, a world point, or nil when the boat is moored at a lit island);
/// and — once a shimenawa is tied — a pool of light around the north port.
/// `portLight` 0 → 1 opens the port's light (animatable); it stays lit after.
struct WorldFogView: View, Animatable {
    let screen: CGSize
    let origin: CGPoint   // world point (screen units) at this view's top-left
    var portLight: CGFloat
    var boatLight: CGPoint? = nil
    /// North island areas lit by clearing stages (world points): fully lit ones, and the
    /// newest ones fading in with `newAreaAmount` 0 → 1.
    var areaLights: [CGPoint] = []
    var newAreaLights: [CGPoint] = []
    var newAreaAmount: CGFloat = 1

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(portLight, newAreaAmount) }
        set { portLight = newValue.first; newAreaAmount = newValue.second }
    }

    /// How much of the darkness lifts over the north island's whole screen once the
    /// shimenawa is tied (0 = none, 1 = fully lit). 0.5 leaves it half-dark.
    static let islandReveal: CGFloat = 0.5

    /// Light radii, as fractions of the screen width (times northArtScale).
    static let portRadius: CGFloat = 0.268
    static let stageRadius: CGFloat = 0.214

    /// The north island's whole screen, half-lit once landed, with soft edges.
    private func northHalfLight(_ ctx: GraphicsContext, amount: CGFloat) {
        let a = Self.islandReveal * amount
        guard a > 0 else { return }
        let top = WorldLayout.world(CGPoint(x: 0, y: 0), on: .north)
        let r = CGRect(x: (top.x - origin.x) * screen.width, y: (top.y - origin.y) * screen.height,
                       width: screen.width, height: screen.height)
        let feather = screen.height * 0.18
        for i in 0..<6 {
            let grow = feather * CGFloat(i) / 5
            ctx.fill(Path(roundedRect: r.insetBy(dx: -grow, dy: -grow), cornerRadius: grow + 20),
                     with: .color(.black.opacity(a * (i == 0 ? 1 : 0.18))))
        }
    }

    /// A circle of light, in this view's points.
    private struct Light { var c: CGPoint; var r: CGFloat }

    /// The smallest circle around both circles (exact for two; used incrementally for more).
    private static func enclose(_ a: Light, _ b: Light) -> Light {
        let dx = b.c.x - a.c.x, dy = b.c.y - a.c.y
        let d = (dx * dx + dy * dy).squareRoot()
        if d + b.r <= a.r { return a }
        if d + a.r <= b.r { return b }
        let r = (a.r + d + b.r) / 2
        let t = (r - a.r) / d
        return Light(c: CGPoint(x: a.c.x + dx * t, y: a.c.y + dy * t), r: r)
    }

    private static func enclose(_ lights: [Light]) -> Light? {
        let sorted = lights.sorted { $0.r > $1.r }
        guard var acc = sorted.first else { return nil }
        for l in sorted.dropFirst() { acc = enclose(acc, l) }
        return acc
    }

    /// Open areas on the north island (the port and open stages), merged: circles that
    /// touch or sit close become one circle around them all. A newly opened stage's light
    /// grows from the old circle to the merged one with `newAreaAmount`.
    private func northLights(_ ctx: GraphicsContext) {
        func light(_ p: CGPoint, _ frac: CGFloat) -> Light {
            Light(c: CGPoint(x: (p.x - origin.x) * screen.width, y: (p.y - origin.y) * screen.height),
                  r: frac * screen.width * WorldLayout.northArtScale)
        }
        var all: [(Light, Bool)] = []   // (light, isNew)
        if portLight > 0 {
            var port = light(WorldLayout.world(WorldLayout.northPortLight, on: .north), Self.portRadius)
            port.r *= portLight
            all.append((port, false))
        }
        all += areaLights.map { (light($0, Self.stageRadius), false) }
        all += newAreaLights.map { (light($0, Self.stageRadius), true) }
        guard !all.isEmpty else { return }

        // Group lights that touch or nearly touch (gap under 20% of their radii)
        var group = Array(0..<all.count)
        func root(_ i: Int) -> Int { var i = i; while group[i] != i { i = group[i] }; return i }
        for i in 0..<all.count {
            for j in (i + 1)..<all.count {
                let a = all[i].0, b = all[j].0
                let d = hypot(a.c.x - b.c.x, a.c.y - b.c.y)
                if d < (a.r + b.r) * 1.2 { group[root(j)] = root(i) }
            }
        }
        for g in Set((0..<all.count).map(root)) {
            let members = (0..<all.count).filter { root($0) == g }.map { all[$0] }
            guard let full = Self.enclose(members.map(\.0)) else { continue }
            var shown = full
            if members.contains(where: { $0.1 }) {
                if let old = Self.enclose(members.filter { !$0.1 }.map(\.0)) {
                    let t = newAreaAmount
                    shown = Light(c: CGPoint(x: old.c.x + (full.c.x - old.c.x) * t, y: old.c.y + (full.c.y - old.c.y) * t),
                                  r: old.r + (full.r - old.r) * t)
                } else {
                    shown.r = full.r * newAreaAmount
                }
            }
            guard shown.r > 0 else { continue }
            ctx.fill(Path(ellipseIn: CGRect(x: shown.c.x - shown.r, y: shown.c.y - shown.r,
                                            width: 2 * shown.r, height: 2 * shown.r)),
                     with: .radialGradient(Gradient(stops: [.init(color: .black, location: 0),
                                                            .init(color: .black, location: 0.55),
                                                            .init(color: .black.opacity(0), location: 1)]),
                                           center: shown.c, startRadius: 0, endRadius: shown.r))
        }
    }

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(0.9)))
            ctx.blendMode = .destinationOut
            let feather = screen.height * 0.18
            for lit in litRects() {
                // Solid inside, soft falloff outward
                for i in 0..<6 {
                    let grow = feather * CGFloat(i) / 5
                    ctx.fill(Path(roundedRect: lit.insetBy(dx: -grow, dy: -grow), cornerRadius: grow + 20),
                             with: .color(.black.opacity(i == 0 ? 1 : 0.18)))
                }
            }

            if let boat = boatLight {
                // The kobune's lantern: a soft circle of light around the boat
                let c = CGPoint(x: (boat.x - origin.x) * screen.width, y: (boat.y - origin.y) * screen.height)
                let r = 0.32 * screen.width
                ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)),
                         with: .radialGradient(Gradient(stops: [.init(color: .black, location: 0),
                                                                .init(color: .black, location: 0.35),
                                                                .init(color: .black.opacity(0), location: 1)]),
                                               center: c, startRadius: 0, endRadius: r))
            }

            // Two levels of dark on the north island: once the shimenawa is tied, its whole
            // screen lifts to half-dark; the port and open stages are fully lit, nearby
            // lights merging into one circle.
            northHalfLight(ctx, amount: portLight)
            northLights(ctx)
        }
        .allowsHitTesting(false)
    }

    private func litRects() -> [CGRect] {
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: (x - origin.x) * screen.width, y: (y - origin.y) * screen.height,
                   width: w * screen.width, height: h * screen.height)
        }
        // The open sea between islands stays dark; the boat's lantern lights its way
        return [
            rect(0, 0, 1, 1),                                     // home island
        ]
    }
}

// MARK: - Voyage boat (moored)

/// The small boat with a bow lantern. Its lantern glows and it bobs when a
/// voyage is ready — the only cue, no text. Until it's taken, a glowing
/// shimenawa lies on deck: the key for landing on a new island.
/// The kobune art: art/kobuneSprite.png and kobuneLitSprite.png (same 48×32 canvas).
/// Shown at 4/3 pt per art pixel — 4 screen px per art px on 3× phones, the same
/// pixel size as the avatar riding in it — so the two read as one picture.
enum KobuneArt {
    static let pixels = CGSize(width: 48, height: 32)
    static let pointsPerPixel: CGFloat = 4.0 / 3
    static let size = CGSize(width: pixels.width * pointsPerPixel, height: pixels.height * pointsPerPixel)

    /// Center of the lantern (lower left of the art), in art pixels.
    static let lantern = CGPoint(x: 8.5, y: 22.5)
    /// The rider's 32×32 avatar canvas: its top-left in boat art pixels
    /// ((8, 0) = centered). Drawn on top of the boat (the whole avatar shows),
    /// raised 8 px so it stands on the deck.
    static let riderTopLeft = CGPoint(x: 8, y: -8)
    static let riderSide: CGFloat = 32 * pointsPerPixel

    /// Offset in points from the boat's center to a point in the art (mirrored when flipped).
    static func offset(ofPixel p: CGPoint, flipped: Bool = false) -> CGSize {
        let x = (p.x - pixels.width / 2) * pointsPerPixel
        return CGSize(width: flipped ? -x : x, height: (p.y - pixels.height / 2) * pointsPerPixel)
    }

    static var riderOffset: CGSize {
        offset(ofPixel: CGPoint(x: riderTopLeft.x + 16, y: riderTopLeft.y + 16))
    }

    static let lanternColor = Color(red: 1, green: 0.75, blue: 0.4)
}

/// The avatar standing in the boat, at the boat's pixel size.
struct KobuneRider: View {
    let avatarName: String
    var flipped = false

    var body: some View {
        AvatarSprite(name: avatarName)
            .frame(width: KobuneArt.riderSide, height: KobuneArt.riderSide)
            .scaleEffect(x: flipped ? -1 : 1, y: 1)
            .offset(x: flipped ? -KobuneArt.riderOffset.width : KobuneArt.riderOffset.width,
                    y: KobuneArt.riderOffset.height)
    }
}

struct VoyageBoatView: View {
    let ready: Bool              // glow cue
    let bottleFill: Double       // 0…1 of the bottle being filled
    let fullBottles: Int
    var flipped = false
    var showsBottle = true
    var showsShimenawa = false
    /// The avatar riding in the boat (e.g. waiting at the dock), drawn on top of it.
    var rider: String? = nil
    /// 1 → 0: the lantern catching (a bigger, brighter burst of its glow).
    var flare: CGFloat = 0
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            TimelineView(.animation(paused: !ready)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let pulse = ready ? 0.5 + 0.5 * sin(t * 2.4) : 0
                let bob = ready ? CGFloat(sin(t * 1.6)) * 2 : 0
                ZStack {
                    if ready || flare > 0 {
                        // The lit lantern's glow (lower left of the art)
                        let l = KobuneArt.offset(ofPixel: KobuneArt.lantern, flipped: flipped)
                        Circle()
                            .fill(RadialGradient(colors: [KobuneArt.lanternColor.opacity(min(1, 0.25 + 0.3 * pulse + 0.6 * flare)), .clear],
                                                 center: .center, startRadius: 0, endRadius: 30))
                            .frame(width: 60, height: 60)
                            .scaleEffect(1 + 1.2 * flare)
                            .offset(x: l.width, y: l.height + bob)
                    }
                    ZStack {
                        Image(ready ? "kobuneLitSprite" : "kobuneSprite")
                            .interpolation(.none)
                            .resizable()
                            .frame(width: KobuneArt.size.width, height: KobuneArt.size.height)
                            .scaleEffect(x: flipped ? -1 : 1, y: 1)
                        if let rider {
                            KobuneRider(avatarName: rider, flipped: flipped)
                                .transition(.opacity)
                        }
                    }
                    .offset(y: bob)
                    if showsShimenawa {
                        GlowingKeepsake(sprite: "shimenawaSprite", size: ItemArt.onDeckSize, glowing: ready)
                            .offset(x: flipped ? 6 : -6, y: 4)
                    }
                }
            }
            .overlay(alignment: flipped ? .leading : .trailing) {
                // Beside the boat, on the side away from the screen edge
                if showsBottle {
                    BottleGauge(fill: bottleFill, fullBottles: fullBottles)
                        .offset(x: flipped ? -40 : 40, y: 6)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Bottle with its hotaru lights; full bottles shown as small glowing dots above it.
struct BottleGauge: View {
    let fill: Double
    let fullBottles: Int

    private static let lime = Color(red: 0.85, green: 1.0, blue: 0.25)

    var body: some View {
        VStack(spacing: 2) {
            if fullBottles > 0 {
                HStack(spacing: 2) {
                    ForEach(0..<min(fullBottles, 5), id: \.self) { _ in
                        Rectangle().fill(Self.lime).frame(width: 3, height: 3)
                    }
                }
            }
            BottleWithLights(count: Int((max(0, min(1, fill)) * Double(HotaruEconomy.perBottle)).rounded()),
                             size: BottleIcon.size)
        }
        .padding(6)
        .background(Color.black.opacity(0.35))
        .allowsHitTesting(false)
    }
}

// MARK: - Sailing

/// The boat crossing between islands, with the avatar on deck. MainMapView
/// moves `position` (world screen units) every frame along the voyage legs.
struct SailingBoatView: View {
    let position: CGPoint
    let facingLeft: Bool
    /// Seconds into the voyage; drives a slow rocking on the waves.
    let clock: Double
    let screen: CGSize
    var avatarName: String = LocalStorageService.shared.getSelectedAvatar()

    var body: some View {
        let lantern = KobuneArt.offset(ofPixel: KobuneArt.lantern)
        ZStack {
            // The lantern's glow, behind everything (flips with the boat)
            Circle()
                .fill(RadialGradient(colors: [KobuneArt.lanternColor.opacity(0.45), .clear],
                                     center: .center, startRadius: 0, endRadius: 40))
                .frame(width: 80, height: 80)
                .offset(lantern)
            Image("kobuneLitSprite")
                .interpolation(.none)
                .resizable()
                .frame(width: KobuneArt.size.width, height: KobuneArt.size.height)
            KobuneRider(avatarName: avatarName)
        }
        .scaleEffect(x: facingLeft ? -1 : 1, y: 1)
        .offset(y: 2 * sin(clock * 3))
        .position(x: position.x * screen.width, y: position.y * screen.height)
        .allowsHitTesting(false)
    }

    /// Quadratic curve from `a` to `b` bending toward `control` (world screen units).
    static func curve(_ a: CGPoint, _ control: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        let m = 1 - t
        return CGPoint(x: m * m * a.x + 2 * m * t * control.x + t * t * b.x,
                       y: m * m * a.y + 2 * m * t * control.y + t * t * b.y)
    }
}

/// Items carried in NIMOTSU (shimenawa, omamori, …) are drawn on a 32×32 canvas.
/// Shown at 4/3 pt per pixel — the same pixel size as the avatar and kobune, and
/// whole screen pixels on 3× displays, so they stay sharp.
enum ItemArt {
    /// In the bag, in speech bubbles, and in flight: 32 px × 4/3 ≈ 43 pt.
    static let slotSize = CGSize(width: 128.0 / 3, height: 128.0 / 3)
    /// Lying on the kobune's deck, small beside the rider: 32 px × 2/3 ≈ 21 pt.
    static let onDeckSize = CGSize(width: 64.0 / 3, height: 64.0 / 3)
}

/// A collectible on the map: its sprite with a soft pulsing glow (or plain, unlit).
struct GlowingKeepsake: View {
    let sprite: String
    let size: CGSize
    var strong = false
    var glowing = true

    var body: some View {
        TimelineView(.animation(paused: !glowing)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let pulse = 0.5 + 0.5 * sin(t * (strong ? 4 : 2.4))
            ZStack {
                if glowing {
                    Ellipse()
                        .fill(RadialGradient(colors: [Color(red: 1, green: 0.85, blue: 0.5).opacity((strong ? 0.45 : 0.3) + 0.3 * pulse), .clear],
                                             center: .center, startRadius: 0, endRadius: max(size.width, size.height)))
                        // Round for square items (32×32 NIMOTSU art); otherwise as before
                        .frame(width: size.width * 2.2,
                               height: size.width == size.height ? size.width * 2.2 : max(size.height * 3, size.width))
                }
                Image(sprite)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: size.width, height: size.height)
                    .rotationEffect(.degrees(strong || !glowing ? 0 : sin(t * 1.3) * 4))
            }
        }
    }
}

/// An item flying across the screen (e.g. into the NIMOTSU icon), along an arc.
struct FlyingKeepsakeView: View, Animatable {
    var progress: Double
    let sprite: String
    let from: CGPoint
    let to: CGPoint
    let size: CGSize

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let u = CGFloat(progress)
        let lift = -80 * 4 * u * (1 - u)          // rises, then drops in
        let x = from.x + (to.x - from.x) * u
        let y = from.y + (to.y - from.y) * u + lift
        GlowingKeepsake(sprite: sprite, size: CGSize(width: size.width * (1 - 0.4 * u), height: size.height * (1 - 0.4 * u)),
                        strong: true)
            .position(x: x, y: y)
            .allowsHitTesting(false)
    }
}

/// The dock's two rocks: art/dockRocks.png, and art/dockRocksShimenawa.png (same
/// 80×24 canvas) once the shimenawa hangs between them. Shown at 2 pt per art
/// pixel (50% larger than the kobune's 4/3; whole screen pixels, so still sharp).
enum DockRocksArt {
    static let pixels = CGSize(width: 80, height: 24)
    /// 8/3 (user, 2026-11-25: twice as long and tall as 4/3); sharp on 3× screens.
    static let pointsPerPixel: CGFloat = 8.0 / 3
    static let size = CGSize(width: pixels.width * pointsPerPixel,
                             height: pixels.height * pointsPerPixel)
    /// Middle of the hung rope, in art pixels: where the flying shimenawa lands.
    static let ropeMid = CGPoint(x: 45, y: 11)

    /// Offset in points from the art's center to `ropeMid`.
    static var ropeOffset: CGSize {
        CGSize(width: (ropeMid.x - pixels.width / 2) * pointsPerPixel,
               height: (ropeMid.y - pixels.height / 2) * pointsPerPixel)
    }
}

/// The haze across the dock of an island you haven't landed on: you can't step
/// ashore without hanging a shimenawa.
struct MistBarrierView: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .linearGradient(Gradient(colors: [.clear, Color.white.opacity(0.22), .clear]),
                                               startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: size.height)))
                // Drifting pixels
                let cell: CGFloat = 4
                for i in 0..<40 {
                    let seed = Double(i) * 12.9898
                    let x = (sin(seed) * 0.5 + 0.5) * size.width
                    let drift = CGFloat((t * (8 + Double(i % 5) * 3)).truncatingRemainder(dividingBy: Double(size.width)))
                    let px = (x + drift).truncatingRemainder(dividingBy: size.width)
                    let py = (cos(seed * 1.7) * 0.5 + 0.5) * size.height
                    let a = 0.25 + 0.25 * sin(t * 1.5 + seed)
                    ctx.fill(Path(CGRect(x: px, y: py, width: cell, height: cell)),
                             with: .color(.white.opacity(a)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Forest, bridge sign, bridge (placeholders)

/// The forest on the north island: the log stage (Stage.forest). Pixel pines drawn in
/// code until real art exists. Tap once to walk there, again to open its intro.
struct ForestPlaceholderView: View {
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 2) {
                ForestPinesView(px: 4)
                Text("FOREST")
                    .font(.pixelify(size: 10, weight: .bold))
                    .foregroundColor(.white.opacity(0.85))
                    .shadow(color: .black, radius: 2)
            }
        }
        .buttonStyle(.plain)
    }
}

/// A wooden sign at the water's edge: the east side needs a bridge. Tapping opens a
/// card with the log cost and, once there are enough logs, BUILD.
struct BridgeSignView: View {
    let showCard: Bool
    let logsHeld: Int
    let cost: Int
    let onTap: () -> Void
    let onBuild: () -> Void

    private static let wood = Color(red: 0.55, green: 0.38, blue: 0.22)
    private static let dark = Color(red: 0.32, green: 0.21, blue: 0.12)

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                ZStack {
                    Rectangle().fill(Self.wood).frame(width: 30, height: 18)
                    Rectangle().stroke(Self.dark, lineWidth: 2).frame(width: 30, height: 18)
                    Image("logSprite").interpolation(.none).resizable().frame(width: 16, height: 16)
                }
                Rectangle().fill(Self.dark).frame(width: 4, height: 14)
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            if showCard {
                VStack(spacing: 8) {
                    Text("A BRIDGE IS NEEDED")
                        .font(.pixelify(size: 12, weight: .bold))
                        .foregroundColor(.white)
                    Text("The water blocks the east side.")
                        .font(.pixelify(size: 10))
                        .foregroundColor(.white.opacity(0.75))
                    HStack(spacing: 6) {
                        Image("logSprite").interpolation(.none).resizable().frame(width: 24, height: 24)
                        Text("\(min(logsHeld, cost)) / \(cost)")
                            .font(.pixelify(size: 14, weight: .bold))
                            .foregroundColor(logsHeld >= cost ? Color(red: 0.86, green: 0.66, blue: 0.42) : .white.opacity(0.6))
                    }
                    if logsHeld >= cost {
                        Button(action: onBuild) {
                            Text("BUILD")
                                .font(.pixelify(size: 14, weight: .bold))
                                .foregroundColor(.black)
                                .frame(width: 110, height: 34)
                                .background(Color.yellow)
                                .overlay(Rectangle().stroke(Color.white, lineWidth: 2))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("Cut logs in the forest")
                            .font(.pixelify(size: 10))
                            .foregroundColor(.white.opacity(0.6))
                    }
                }
                .padding(12)
                .frame(width: 200)
                .background(Color.black.opacity(0.88))
                .overlay(Rectangle().stroke(Color.white.opacity(0.4), lineWidth: 1))
                .offset(y: -56)
                .transition(.opacity)
            }
        }
    }
}

/// Placeholder volcano for the north rim, in pixel cells: a cone with a glowing crater
/// and a wisp of smoke. 18×14 pixels at `px` points each. To be replaced by the user's art.
struct VolcanoPlaceholderView: View {
    var px: CGFloat = 5

    private static let rock = Color(red: 0.36, green: 0.30, blue: 0.27)
    private static let rockLight = Color(red: 0.48, green: 0.41, blue: 0.36)
    private static let rockDark = Color(red: 0.24, green: 0.20, blue: 0.18)
    private static let lava = Color(red: 0.98, green: 0.45, blue: 0.16)
    private static let glow = Color(red: 1.0, green: 0.78, blue: 0.35)
    private static let smoke = Color(white: 0.75)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 8)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, _ in
                let p = px
                func cell(_ x: Int, _ y: Int, _ c: Color) {
                    ctx.fill(Path(CGRect(x: CGFloat(x) * p, y: CGFloat(y) * p, width: p, height: p)), with: .color(c))
                }
                // Cone: rows 4…13, widening downward
                for row in 4..<14 {
                    let half = 2 + (row - 4)
                    for x in (9 - half)...(8 + half) where x >= 0 && x < 18 {
                        let left = x < 9
                        var c = left ? Self.rockLight : Self.rock
                        if (x + row) % 4 == 0 { c = Self.rockDark }
                        cell(x, row, c)
                    }
                }
                // Crater rim and lava
                for x in 7...10 { cell(x, 4, Self.rockDark) }
                for x in 8...9 { cell(x, 4, Self.lava) }
                let flicker = 0.5 + 0.5 * sin(t * 5)
                cell(8, 3, Self.glow.opacity(0.4 + 0.4 * flicker))
                cell(9, 3, Self.lava.opacity(0.5 + 0.4 * (1 - flicker)))
                // Lava streaks
                cell(8, 5, Self.lava); cell(9, 6, Self.lava.opacity(0.7)); cell(8, 7, Self.lava.opacity(0.5))
                // Smoke puffs drifting up
                for k in 0..<3 {
                    let phase = (t * 0.35 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                    let y = 3 - Int(phase * 4)
                    let x = 9 + Int(sin(phase * 6 + Double(k)) * 1.5)
                    if y >= 0 { cell(x, y, Self.smoke.opacity(0.6 * (1 - phase))) }
                }
            }
            .frame(width: 18 * px, height: 14 * px)
        }
        .allowsHitTesting(false)
    }
}

/// A plank bridge between two points (in this view's points), drawn in pixel steps.
struct PlankBridgeView: View {
    let from: CGPoint
    let to: CGPoint

    private static let plank = Color(red: 0.62, green: 0.44, blue: 0.26)
    private static let plank2 = Color(red: 0.52, green: 0.36, blue: 0.20)
    private static let rail = Color(red: 0.32, green: 0.21, blue: 0.12)

    var body: some View {
        Canvas { ctx, _ in
            let p: CGFloat = 4
            let len = to.x - from.x
            let n = max(1, Int(len / p))
            for i in 0..<n {
                let x = from.x + CGFloat(i) * p
                ctx.fill(Path(CGRect(x: x, y: from.y - 3 * p, width: p, height: 6 * p)),
                         with: .color(i % 2 == 0 ? Self.plank : Self.plank2))
            }
            ctx.fill(Path(CGRect(x: from.x, y: from.y - 4 * p, width: len, height: p)), with: .color(Self.rail))
            ctx.fill(Path(CGRect(x: from.x, y: from.y + 3 * p, width: len, height: p)), with: .color(Self.rail))
            for x in stride(from: from.x, through: to.x, by: 4 * p) {
                ctx.fill(Path(CGRect(x: x, y: from.y - 6 * p, width: p, height: 2 * p)), with: .color(Self.rail))
            }
        }
        .allowsHitTesting(false)
    }
}

/// A cluster of pixel pines on a 23×23 pixel grid, `px` points per pixel.
struct ForestPinesView: View {
    let px: CGFloat

    private static let dark = Color(red: 0.12, green: 0.33, blue: 0.22)
    private static let mid = Color(red: 0.18, green: 0.45, blue: 0.28)
    private static let trunk = Color(red: 0.36, green: 0.24, blue: 0.15)
    /// Trees: (x, y of the trunk base in pixels, height in pixels)
    private static let trees: [(Int, Int, Int)] = [(4, 16, 11), (11, 13, 13), (18, 17, 10), (8, 21, 9), (15, 22, 9)]

    var body: some View {
        Canvas { ctx, _ in
            let p = px
            for (x, base, h) in Self.trees.sorted(by: { $0.1 < $1.1 }) {
                ctx.fill(Path(CGRect(x: CGFloat(x) * p, y: CGFloat(base - 2) * p, width: p, height: 2 * p)),
                         with: .color(Self.trunk))
                for row in 0..<(h - 2) {
                    let half = (row + 2) / 3
                    let y = CGFloat(base - h + row) * p
                    ctx.fill(Path(CGRect(x: CGFloat(x - half) * p, y: y, width: CGFloat(2 * half + 1) * p, height: p)),
                             with: .color(row % 3 == 2 ? Self.dark : Self.mid))
                }
            }
        }
        .frame(width: 23 * px, height: 23 * px)
    }
}
