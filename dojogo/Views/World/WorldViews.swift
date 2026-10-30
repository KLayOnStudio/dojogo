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
    /// Zoomed out to half size, nudged north so the new island peeks in.
    static let overviewFromHome = WorldCamera(scale: 0.5, center: CGPoint(x: 0.5, y: 0.15))
    static let overviewFromNorth = WorldCamera(scale: 0.5, center: CGPoint(x: 0.5, y: -0.1))

    static func at(_ island: Island) -> WorldCamera { island == .home ? .home : .north }

    /// During a voyage: zoomed out a little, tracking the boat. It follows the
    /// boat fully north–south but only half its sideways swing, to stay calm.
    static func following(boatAt p: CGPoint) -> WorldCamera {
        WorldCamera(scale: 0.75, center: CGPoint(x: 0.5 + (p.x - 0.5) * 0.5, y: p.y))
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

/// The boat crossing between islands, with the avatar on deck. `progress` 0 → 1
/// runs from `start` to `end` (world screen units) along a gentle curve through
/// the lit route. MainMapView steps `progress` every frame so the camera can follow.
struct SailingBoatView: View {
    var progress: Double
    let start: CGPoint
    let end: CGPoint
    let screen: CGSize
    var avatarName: String = LocalStorageService.shared.getSelectedAvatar()

    var body: some View {
        let (p, heading) = Self.point(at: progress, from: start, to: end)
        // A slow rocking on the waves
        let bob = 2 * sin(progress * .pi * 10)
        ZStack {
            Image("kobuneLitSprite")
                .interpolation(.none)
                .resizable()
                .frame(width: 56, height: 42)
            AvatarView(avatarName: avatarName)
                .scaleEffect(0.55)
                .offset(y: -22)
        }
        .scaleEffect(x: heading < 0 ? -1 : 1, y: 1)
        .offset(y: bob)
        .background(
            Circle()
                .fill(RadialGradient(colors: [Color(red: 1, green: 0.75, blue: 0.4).opacity(0.45), .clear],
                                     center: .center, startRadius: 0, endRadius: 40))
                .frame(width: 80, height: 80)
        )
        .position(x: p.x * screen.width, y: p.y * screen.height)
        .allowsHitTesting(false)
    }

    /// Cubic curve through the route between the islands, in world screen units.
    /// Returns the point and its horizontal heading (sign = facing direction).
    static func point(at t: Double, from start: CGPoint, to end: CGPoint) -> (CGPoint, CGFloat) {
        let c1 = CGPoint(x: 0.10, y: -0.02), c2 = CGPoint(x: 0.55, y: -0.12)
        let northbound = end.y < start.y
        let pts = northbound ? [start, c1, c2, end] : [start, c2, c1, end]
        let u = CGFloat(t), m = 1 - u
        let x = m * m * m * pts[0].x + 3 * m * m * u * pts[1].x + 3 * m * u * u * pts[2].x + u * u * u * pts[3].x
        let y = m * m * m * pts[0].y + 3 * m * m * u * pts[1].y + 3 * m * u * u * pts[2].y + u * u * u * pts[3].y
        let dx = 3 * m * m * (pts[1].x - pts[0].x) + 6 * m * u * (pts[2].x - pts[1].x) + 3 * u * u * (pts[3].x - pts[2].x)
        return (CGPoint(x: x, y: y), dx)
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
