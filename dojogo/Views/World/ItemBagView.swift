// ItemBagView.swift
// DojoGo - Nimotsu (furoshiki bag): what the player is carrying
//
// Bottles of hotaru (full ones glowing, the one being filled partly lit),
// the hotaru count, and keepsakes: the shimenawa (key for landing on a new
// island) — glowing and tappable while the boat waits at an island's dock.
// In a dark stage, a full bottle is tappable too: an icon-only question
// (bottle → candle, ✓ ✗) asks whether to light the candle with it.
// The tegami (letters) lives here too: lit with an unread count when there's
// mail, greyed out once everything is read (still opens the inbox to re-read).
// Empty slots hint that there's more to collect.

import SwiftUI

struct ItemBagView: View {
    let hotaruHeld: Int
    let shimenawaHeld: Int
    /// Logs cut in the forest (wood for a bigger ship, later).
    var logsHeld = 0
    /// Non-nil while offshore at an island: tapping the shimenawa uses it to land.
    var onUseShimenawa: (() -> Void)? = nil
    /// Non-nil in a dark stage that can be lit: a full bottle lights its candle.
    var onUseBottle: (() -> Void)? = nil
    /// What the bottle lights, shown in the question: a shrine candle, or the kobune.
    var bottleTarget = "candleSprite"
    var bottleTargetSize = CGSize(width: 15, height: 35)
    /// Unread letters (announcements + notifications); `hasUnread` covers news without a count.
    var unreadLetters = 0
    var hasUnread = false
    var onOpenTegami: () -> Void = {}

    @Environment(\.dismiss) private var dismiss
    @State private var askingBottle = false
    @State private var shake: CGFloat = 0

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
                        .frame(width: 32, height: 32)   // 32×32 art at 1 pt per px: sharp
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
                        .frame(width: 64.0 / 3, height: 64.0 / 3)   // sharp: 2 screen px per art px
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
                                GlowingKeepsake(sprite: "shimenawaSprite", size: ItemArt.slotSize,
                                                strong: onUseShimenawa != nil)
                                    .frame(width: 72, height: 64)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(onUseShimenawa == nil)
                        }
                    }
                    .frame(width: 72)
                    slot { tegami }.frame(width: 72)
                    slot { logsBox }.frame(width: 72)
                    Spacer()
                }

                Spacer()
            }
            .padding(20)
        }
        // Pinned to the bottom, over the keepsakes, so the bag doesn't grow past half height
        .overlay(alignment: .bottom) {
            if askingBottle {
                useBottleQuestion
                    .background(Color.black)
                    .padding(20)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .presentationDetents([.medium, .large])
        #if DEBUG
        .onAppear {
            // Simulator testing: show the bottle question without a tap
            if ProcessInfo.processInfo.arguments.contains("-autoAskBottle") && onUseBottle != nil { askingBottle = true }
        }
        #endif
    }

    /// Letters: lit with an unread badge when there's mail, greyed out otherwise.
    /// Always opens the inbox, so old letters can be re-read.
    private var tegami: some View {
        Button(action: onOpenTegami) {
            TimelineView(.animation(paused: !hasUnread)) { timeline in
                let pulse = hasUnread ? 0.5 + 0.5 * sin(timeline.date.timeIntervalSinceReferenceDate * 2.4) : 0
                ZStack(alignment: .topTrailing) {
                    Image("tegami")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 34, height: 34)
                        .saturation(hasUnread ? 1 : 0)
                        .opacity(hasUnread ? 0.85 + 0.15 * pulse : 0.3)
                        .scaleEffect(hasUnread ? 1 + 0.04 * pulse : 1)
                    if hasUnread {
                        ZStack {
                            Circle()
                                .fill(Color.red)
                                .frame(width: unreadLetters > 0 ? 16 : 10, height: unreadLetters > 0 ? 16 : 10)
                            if unreadLetters > 0 {
                                Text("\(min(unreadLetters, 9))")
                                    .font(.pixelify(size: 8, weight: .bold))
                                    .foregroundColor(.white)
                            }
                        }
                        .offset(x: 6, y: -6)
                    }
                }
                .frame(width: 72, height: 64)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func bottle(at i: Int) -> some View {
        if i < fullBottles {
            if onUseBottle != nil {
                Button(action: {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.easeOut(duration: 0.2)) { askingBottle = true }
                }) {
                    BottleIcon(fill: 1, glow: true, strong: true)
                        .frame(width: 60, height: 64)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                BottleIcon(fill: 1, glow: true)
            }
        } else if i == fullBottles {
            // Still filling: not usable yet
            BottleIcon(fill: partial, glow: false)
                .opacity(partial > 0 ? 1 : 0.4)
                .offset(x: shake)
                .frame(width: 60, height: 64)
                .contentShape(Rectangle())
                .onTapGesture(perform: notFull)
        }
    }

    /// Light the candle (or the kobune's lantern) with a bottle? Icons only: bottle → target, ✓ ✗.
    private var useBottleQuestion: some View {
        HStack(spacing: 18) {
            BottleIcon(fill: 1, glow: true)
            Text("→")
                .font(.pixelify(size: 20, weight: .bold))
                .foregroundColor(.white.opacity(0.6))
            Image(bottleTarget)
                .interpolation(.none)
                .resizable()
                .frame(width: bottleTargetSize.width, height: bottleTargetSize.height)
            Spacer()
            Button(action: {
                askingBottle = false
                onUseBottle?()
            }) {
                Text("✓")
                    .font(.pixelify(size: 22, weight: .bold))
                    .foregroundColor(.black)
                    .frame(width: 48, height: 40)
                    .background(Self.lime)
                    .overlay(Rectangle().stroke(Color.white, lineWidth: 2))
            }
            .buttonStyle(.plain)
            Button(action: { withAnimation(.easeOut(duration: 0.2)) { askingBottle = false } }) {
                Text("✕")
                    .font(.pixelify(size: 20, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 48, height: 40)
                    .overlay(Rectangle().stroke(Color.white.opacity(0.6), lineWidth: 2))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Color.white.opacity(0.08))
        .overlay(Rectangle().stroke(Self.lime.opacity(0.5), lineWidth: 1))
    }

    private func notFull() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        withAnimation(.spring(response: 0.15, dampingFraction: 0.2)) { shake = 6 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { shake = 0 }
        }
    }

    /// Logs from the forest: the log icon, with how many in the corner of the box.
    @ViewBuilder
    private var logsBox: some View {
        if logsHeld > 0 {
            ZStack(alignment: .topTrailing) {
                Image("logSprite")
                    .interpolation(.none)
                    .resizable()
                    .frame(width: ItemArt.slotSize.width, height: ItemArt.slotSize.height)
                    .frame(width: 72, height: 64)
                Text("\(logsHeld)")
                    .font(.pixelify(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color(red: 0.55, green: 0.38, blue: 0.22))
                    .padding(4)
            }
        }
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

/// The mark on the NIMOTSU icon for the first full bottle: a small pulsing hotaru-lime
/// dot (the red badge stays for letters).
struct FirstBottleMark: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            let pulse = 0.5 + 0.5 * sin(timeline.date.timeIntervalSinceReferenceDate * 3)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [BottleArt.lime.opacity(0.6 * pulse), .clear],
                                         center: .center, startRadius: 0, endRadius: 11))
                    .frame(width: 22, height: 22)
                Circle()
                    .fill(BottleArt.lime)
                    .frame(width: 10, height: 10)
                    .overlay(Circle().stroke(Color.black, lineWidth: 1.5))
            }
        }
        .frame(width: 12, height: 12)
        .allowsHitTesting(false)
    }
}

/// A bottle of hotaru: the bottle with its hotaru lights inside, glowing when full.
struct BottleIcon: View {
    let fill: Double
    var glow = false
    var strong = false      // pulsing: ready to use

    /// 2 pt per art pixel (17×25 art → 34×50): sharp, and fits a 64 pt slot.
    static let size = BottleArt.size(pointsPerPixel: 2)

    private static let lime = Color(red: 0.85, green: 1.0, blue: 0.25)

    var body: some View {
        BottleWithLights(count: Int((max(0, min(1, fill)) * Double(HotaruEconomy.perBottle)).rounded()),
                         size: Self.size)
            // The glow is a background so its 60 pt circle never changes the bottle's
            // layout — full and filling bottles line up the same in their slots.
            .background {
                if glow {
                    TimelineView(.animation(paused: !strong)) { timeline in
                        let pulse = strong ? 0.5 + 0.5 * sin(timeline.date.timeIntervalSinceReferenceDate * 4) : 0
                        Circle()
                            .fill(RadialGradient(colors: [Self.lime.opacity(0.35 + 0.3 * pulse), .clear],
                                                 center: .center, startRadius: 0, endRadius: 30))
                            .frame(width: 60, height: 60)
                    }
                    // Centered on the glass (the body), not the whole image with the cork
                    .offset(y: (BottleArt.interior.midY - 0.5) * Self.size.height)
                    .allowsHitTesting(false)
                }
            }
            .frame(width: Self.size.width, height: Self.size.height)
    }
}
