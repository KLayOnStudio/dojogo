// BottleLights.swift
// DojoGo - The hotaru light inside a bottle
//
// One soft glow per hotaru, each drifting on its own path inside the glass and
// blinking out of step. When the bottle is full the glass fills with light and
// every glow pulses together. Drawn in code over the bottle art (additively),
// so it works with any bottle image; only `BottleArt.interior` depends on the art.

import SwiftUI

enum BottleArt {
    /// The inside of the glass (the round body below the neck) as a fraction of
    /// the bottle image. Re-tune when the bottle art changes.
    /// art/bottleSprite.png 17×25: columns 2…14, rows 6…21.
    static let interior = CGRect(x: 2.0 / 17, y: 6.0 / 25, width: 13.0 / 17, height: 16.0 / 25)

    /// The art's size in pixels (its 1× size in points).
    static let pixels: CGSize = UIImage(named: "bottleSprite")?.size ?? CGSize(width: 17, height: 25)

    /// Display size at a whole number of points per art pixel, so it stays sharp.
    static func size(pointsPerPixel: CGFloat) -> CGSize {
        CGSize(width: pixels.width * pointsPerPixel, height: pixels.height * pointsPerPixel)
    }

    static let lime = Color(red: 0.85, green: 1.0, blue: 0.25)

    /// Lights for `count` hotaru in a bottle that holds `capacity`, inside `glass`.
    /// `boost` (0…1) brightens everything briefly, e.g. when a hotaru lands.
    static func drawLights(in ctx: inout GraphicsContext, glass: CGRect, count: Int, capacity: Int,
                           time t: Double, boost: Double = 0) {
        guard count > 0, capacity > 0, glass.width > 0 else { return }
        let full = count >= capacity
        var c = ctx
        c.clip(to: Path(roundedRect: glass, cornerRadius: glass.width * 0.25))
        c.blendMode = .plusLighter

        let syncPulse = 0.5 + 0.5 * sin(t * 2.4)
        if full {
            // Filled: the whole glass glows, breathing in sync with the lights
            let r = max(glass.width, glass.height) * 0.75
            c.fill(Path(glass), with: .radialGradient(
                Gradient(colors: [lime.opacity(0.45 + 0.25 * syncPulse + 0.2 * boost), lime.opacity(0.12)]),
                center: CGPoint(x: glass.midX, y: glass.midY), startRadius: 0, endRadius: r))
        }

        let glowR = min(glass.width, glass.height) * (full ? 0.42 : 0.36)
        let ax = max(0, glass.width / 2 - glowR * 0.45)
        let ay = max(0, glass.height / 2 - glowR * 0.45)
        for i in 0..<min(count, capacity) {
            // Each light's own drift and blink, fixed per slot so it doesn't jump
            let s = Double(i) * 1.618
            let speed = full ? 0.45 : 1.0
            let x = glass.midX + ax * CGFloat(sin(t * (0.7 + 0.13 * Double(i)) * speed + s * 2.1))
            let y = glass.midY + ay * CGFloat(sin(t * (0.9 + 0.17 * Double(i)) * speed + s * 3.7))
            let blink = full ? syncPulse : 0.5 + 0.5 * sin(t * (2.0 + 0.37 * Double(i)) + s * 5.3)
            let a = min(1, 0.35 + 0.55 * blink + 0.3 * boost)
            c.fill(Path(ellipseIn: CGRect(x: x - glowR, y: y - glowR, width: glowR * 2, height: glowR * 2)),
                   with: .radialGradient(Gradient(stops: [
                       .init(color: lime.opacity(a), location: 0),
                       .init(color: lime.opacity(a * 0.35), location: 0.35),
                       .init(color: lime.opacity(0), location: 1),
                   ]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: glowR))
        }
    }
}

/// A bottle image with its hotaru lights, for SwiftUI (NIMOTSU, the boat bubble).
struct BottleWithLights: View {
    let count: Int
    var capacity = HotaruEconomy.perBottle
    let size: CGSize

    var body: some View {
        ZStack {
            Image("bottleSprite")
                .interpolation(.none)
                .resizable()
                .frame(width: size.width, height: size.height)
            if count > 0 {
                TimelineView(.animation) { timeline in
                    Canvas { ctx, canvas in
                        let i = BottleArt.interior
                        let glass = CGRect(x: i.minX * canvas.width, y: i.minY * canvas.height,
                                           width: i.width * canvas.width, height: i.height * canvas.height)
                        BottleArt.drawLights(in: &ctx, glass: glass, count: count, capacity: capacity,
                                             time: timeline.date.timeIntervalSinceReferenceDate)
                    }
                }
                .frame(width: size.width, height: size.height)
                .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}
