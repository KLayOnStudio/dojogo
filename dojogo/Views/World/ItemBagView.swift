// ItemBagView.swift
// DojoGo - Nimotsu (furoshiki bag): what the player is carrying
//
// Bottles of hotaru (full ones glowing, the one being filled partly lit),
// the hotaru count, and keepsakes: the shimenawa (key for landing on a new
// island) — glowing and tappable while the boat waits at an island's mist.
// Empty slots hint that there's more to collect.

import SwiftUI

struct ItemBagView: View {
    let hotaruHeld: Int
    let shimenawaHeld: Int
    /// Non-nil while offshore at an island: tapping the shimenawa uses it to land.
    var onUseShimenawa: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    private static let lime = Color(red: 0.85, green: 1.0, blue: 0.25)
    private static let slots = 8

    private var fullBottles: Int { hotaruHeld / HotaruEconomy.perBottle }
    private var partial: Double {
        Double(hotaruHeld % HotaruEconomy.perBottle) / Double(HotaruEconomy.perBottle)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 24) {
                HStack {
                    Image("furoshikiSprite")
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 28, height: 28)
                    Text("NIMOTSU")
                        .font(.pixelifyHeadline)
                        .foregroundColor(.white)
                    Spacer()
                    Button("DONE") { dismiss() }
                        .font(.pixelifyBodyBold)
                        .foregroundColor(.yellow)
                }

                // Bottles
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 16) {
                    ForEach(0..<Self.slots, id: \.self) { i in
                        slot { bottle(at: i) }
                    }
                }

                HStack(spacing: 8) {
                    Image("hotaruSprite")
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 21, height: 21)
                    Text("× \(hotaruHeld)")
                        .font(.pixelify(size: 20, weight: .bold))
                        .foregroundColor(Self.lime)
                    Spacer()
                }

                // Keepsakes
                HStack(spacing: 12) {
                    slot {
                        if shimenawaHeld > 0 {
                            Button(action: { onUseShimenawa?() }) {
                                GlowingKeepsake(sprite: "shimenawaSprite", size: CGSize(width: 56, height: 18),
                                                strong: onUseShimenawa != nil)
                                    .frame(width: 72, height: 64)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(onUseShimenawa == nil)
                        }
                    }
                    .frame(width: 72)
                    slot { EmptyView() }.frame(width: 72)
                    slot { EmptyView() }.frame(width: 72)
                    Spacer()
                }

                Spacer()
            }
            .padding(20)
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private func bottle(at i: Int) -> some View {
        if i < fullBottles {
            bottleImage(fill: 1, glow: true)
        } else if i == fullBottles && partial > 0 {
            bottleImage(fill: partial, glow: false)
        } else if i == fullBottles {
            bottleImage(fill: 0, glow: false).opacity(0.4)
        }
    }

    private func bottleImage(fill: Double, glow: Bool) -> some View {
        ZStack(alignment: .bottom) {
            if glow {
                Circle()
                    .fill(RadialGradient(colors: [Self.lime.opacity(0.35), .clear],
                                         center: .center, startRadius: 0, endRadius: 30))
                    .frame(width: 60, height: 60)
                    .offset(y: 10)
            }
            Rectangle()
                .fill(Self.lime.opacity(0.85))
                .frame(width: 18, height: 25 * fill)
                .padding(.bottom, 3)
            Image("bottleSprite")
                .interpolation(.none)
                .resizable()
                .frame(width: 30, height: 42)
        }
        .frame(width: 30, height: 42)
    }

    private func slot<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ZStack {
            Rectangle()
                .stroke(Color.white.opacity(0.15), lineWidth: 1)
            content()
        }
        .frame(height: 64)
    }
}

/// The light the avatar carries: a small glowing pixel over the avatar while
/// holding hotaru — faint while the bottle fills, pulsing once a bottle is full.
struct CarriedLightView: View {
    let hotaruHeld: Int

    var body: some View {
        if hotaruHeld > 0 {
            let full = hotaruHeld >= HotaruEconomy.perBottle
            TimelineView(.animation) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let pulse = full ? 0.6 + 0.4 * sin(t * 2.6) : 0.45
                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: [Color(red: 0.85, green: 1.0, blue: 0.25).opacity(0.5 * pulse), .clear],
                                             center: .center, startRadius: 0, endRadius: full ? 12 : 7))
                        .frame(width: 24, height: 24)
                    Rectangle()
                        .fill(Color(red: 0.85, green: 1.0, blue: 0.25).opacity(0.5 + 0.5 * pulse))
                        .frame(width: 4, height: 4)
                }
            }
            .allowsHitTesting(false)
        }
    }
}
