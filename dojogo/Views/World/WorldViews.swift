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

/// Darkness over unexplored sea. Lit: both island maps and the route between them.
struct WorldFogView: View {
    let screen: CGSize
    let origin: CGPoint   // world point (screen units) at this view's top-left

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(0.78)))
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
        }
        .allowsHitTesting(false)
    }

    private func litRects() -> [CGRect] {
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
            CGRect(x: (x - origin.x) * screen.width, y: (y - origin.y) * screen.height,
                   width: w * screen.width, height: h * screen.height)
        }
        return [
            rect(0, 0, 1, 1),                                     // home island
            rect(0, WorldLayout.northIslandOffsetY, 1, 1),        // north island
            rect(0.05, -0.3, 0.9, 0.55),                          // route between them
        ]
    }
}

// MARK: - Voyage boat (moored)

/// The small boat with a bow lantern. Its lantern glows and it bobs when a
/// voyage is ready — the only cue, no text. Until it's taken, a glowing
/// shimenawa lies on deck: the key for landing on a new island.
struct VoyageBoatView: View {
    let ready: Bool              // glow cue
    let bottleFill: Double       // 0…1 of the bottle being filled
    let fullBottles: Int
    var flipped = false
    var showsBottle = true
    var showsShimenawa = false
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            TimelineView(.animation(paused: !ready)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let pulse = ready ? 0.5 + 0.5 * sin(t * 2.4) : 0
                ZStack {
                    if ready {
                        Circle()
                            .fill(RadialGradient(colors: [Color(red: 1, green: 0.75, blue: 0.4).opacity(0.25 + 0.3 * pulse), .clear],
                                                 center: .center, startRadius: 0, endRadius: 30))
                            .frame(width: 60, height: 60)
                            .offset(x: flipped ? -12 : 12, y: -10)
                    }
                    Image(ready ? "kobuneLitSprite" : "kobuneSprite")
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 56, height: 42)
                        .scaleEffect(x: flipped ? -1 : 1, y: 1)
                        .offset(y: ready ? CGFloat(sin(t * 1.6)) * 2 : 0)
                    if showsShimenawa {
                        GlowingKeepsake(sprite: "shimenawaSprite", size: CGSize(width: 26, height: 8), glowing: ready)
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

/// Bottle sprite with its fill level; full bottles shown as small glowing dots above it.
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
            ZStack(alignment: .bottom) {
                // Fill sits inside the glass (bottle sprite interior ≈ x 2…8 of 10, y 5…13 of 14)
                Rectangle()
                    .fill(Self.lime.opacity(0.8))
                    .frame(width: 17, height: 23 * max(0, min(1, fill)))
                    .padding(.bottom, 3)
                Image("bottleSprite")
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 28, height: 40)
            }
            .frame(width: 28, height: 40)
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
        ZStack {
            Image("kobuneLitSprite")
                .interpolation(.none)
                .resizable()
                .frame(width: 56, height: 42)
            AvatarView(avatarName: avatarName)
                .scaleEffect(0.55)
                .offset(y: -22)
        }
        .scaleEffect(x: facingLeft ? -1 : 1, y: 1)
        .offset(y: 2 * sin(clock * 3))
        .background(
            Circle()
                .fill(RadialGradient(colors: [Color(red: 1, green: 0.75, blue: 0.4).opacity(0.45), .clear],
                                     center: .center, startRadius: 0, endRadius: 40))
                .frame(width: 80, height: 80)
        )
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

// MARK: - Island fog

/// Opaque darkness over an island you haven't opened up. `portLight` 0 → 1
/// clears a soft pool of light around the pier (animatable), which stays lit.
/// Drawn in the island's own coordinates (its map fills the frame).
struct IslandFogView: View, Animatable {
    var portLight: CGFloat

    var animatableData: CGFloat {
        get { portLight }
        set { portLight = newValue }
    }

    static let night = Color(red: 0.03, green: 0.05, blue: 0.07)

    var body: some View {
        Canvas { ctx, size in
            // The island's land, sand and shallows, with a soft edge into the sea
            let land = CGRect(x: 0.17 * size.width, y: 0.04 * size.height,
                              width: 0.71 * size.width, height: 0.72 * size.height)
            let feather = size.width * 0.06
            for i in 0..<5 {
                let grow = feather * CGFloat(i) / 4
                ctx.fill(Path(roundedRect: land.insetBy(dx: -grow, dy: -grow), cornerRadius: 30 + grow),
                         with: .color(Self.night.opacity(i == 0 ? 0.96 : 0.25)))
            }

            guard portLight > 0 else { return }
            // Pool of light around the pier: an ellipse, solid in the middle, soft at the rim
            let c = CGPoint(x: WorldLayout.northPortLight.x * size.width, y: WorldLayout.northPortLight.y * size.height)
            let rx = 0.27 * size.width * portLight
            let ry = 0.13 * size.height * portLight
            ctx.blendMode = .destinationOut
            ctx.translateBy(x: c.x, y: c.y)
            ctx.scaleBy(x: 1, y: ry / rx)
            ctx.fill(Path(ellipseIn: CGRect(x: -rx, y: -rx, width: 2 * rx, height: 2 * rx)),
                     with: .radialGradient(Gradient(stops: [.init(color: .black, location: 0),
                                                            .init(color: .black, location: 0.6),
                                                            .init(color: .black.opacity(0), location: 1)]),
                                           center: .zero, startRadius: 0, endRadius: rx))
        }
        .allowsHitTesting(false)
    }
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
                        .frame(width: size.width * 2.2, height: max(size.height * 3, size.width))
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

/// The haze around an island you haven't landed on: the boat can't pass it
/// without a shimenawa.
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
