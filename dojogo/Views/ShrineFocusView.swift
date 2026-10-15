// ShrineFocusView.swift
// DojoGo - Zoomed-in dark shrine for a locked stage
//
// A dim scene: the torii gate in shadow with a row of unlit candles before it.
// Unlit candles show a faint pulsing ring where a hotaru belongs — the only
// hint besides one short line. If the player holds hotaru, they fly in one by
// one from the counter and light the next candle (each spends one hotaru,
// saved as it lands). When the last candle catches, the gate lights up and
// HAJIME appears. Tap outside to dismiss, like KomainuFocusView.

import SwiftUI

struct ShrineFocusView: View {
    let stage: Stage
    let canLight: Bool                  // previous shrine is open
    let lightCandle: () -> Bool         // persist one candle; false if it couldn't
    let onHajime: () -> Void
    let onDismiss: () -> Void

    @State private var lit: Int
    @State private var held: Int
    @State private var flightPos: CGPoint?
    @State private var flashIndex: Int?
    @State private var gateLight: Double   // 0 dark → 1 lit

    private static let amber = Color(red: 1.0, green: 0.72, blue: 0.38)
    private static let lime = Color(red: 0.85, green: 1.0, blue: 0.25)
    private static let gateSize: CGFloat = 180

    init(stage: Stage, canLight: Bool, initialLit: Int, initialHeld: Int,
         lightCandle: @escaping () -> Bool, onHajime: @escaping () -> Void,
         onDismiss: @escaping () -> Void) {
        self.stage = stage
        self.canLight = canLight
        self.lightCandle = lightCandle
        self.onHajime = onHajime
        self.onDismiss = onDismiss
        _lit = State(initialValue: initialLit)
        _held = State(initialValue: initialHeld)
        _gateLight = State(initialValue: initialLit >= stage.candlesRequired ? 1 : 0)
    }

    private var isOpen: Bool { lit >= stage.candlesRequired }
    private var litFraction: Double {
        stage.candlesRequired == 0 ? 1 : Double(lit) / Double(stage.candlesRequired)
    }

    var body: some View {
        GeometryReader { geo in
            let layout = Layout(size: geo.size, count: stage.candlesRequired)
            ZStack {
                Color.black.opacity(0.85)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onDismiss)

                // Warmth gathers behind the gate as candles are lit
                RadialGradient(colors: [Self.amber.opacity(0.1 + 0.3 * max(litFraction, gateLight)), .clear],
                               center: .center, startRadius: 0, endRadius: 220)
                    .frame(width: 440, height: 440)
                    .position(layout.gate)
                    .allowsHitTesting(false)

                Text(stage.name)
                    .font(.pixelify(size: 26, weight: .bold))
                    .foregroundColor(.white.opacity(0.35 + 0.65 * gateLight))
                    .position(x: layout.gate.x, y: layout.gate.y - Self.gateSize / 2 - 36)

                Image("toriiGate")
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: Self.gateSize, height: Self.gateSize)
                    .brightness(-0.55 * (1 - gateLight))
                    .saturation(0.1 + 0.9 * gateLight)
                    .opacity(0.5 + 0.5 * gateLight)
                    .position(layout.gate)

                ForEach(0..<stage.candlesRequired, id: \.self) { i in
                    CandleView(
                        lit: i < lit,
                        hint: canLight && i >= lit,
                        flash: flashIndex == i
                    )
                    .position(layout.candles[i])
                }

                if let p = flightPos {
                    HotaruDot()
                        .position(p)
                        .allowsHitTesting(false)
                }

                footer
                    .position(layout.footer)
            }
            .task { await lightCandles(layout: layout) }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }

    // MARK: - Footer

    @ViewBuilder
    private var footer: some View {
        if isOpen && gateLight >= 1 {
            Button(action: onHajime) {
                Text("HAJIME!")
                    .font(.pixelify(size: 18, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 36)
                    .padding(.vertical, 10)
                    .background(Color.red)
                    .overlay(RoundedRectangle(cornerRadius: 0).stroke(Color.white, lineWidth: 2))
            }
            .transition(.opacity.combined(with: .scale(scale: 0.8)))
        } else if !isOpen {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    HotaruDot()
                    Text("× \(held)")
                        .font(.pixelify(size: 20, weight: .bold))
                        .foregroundColor(Self.lime.opacity(held > 0 ? 0.9 : 0.4))
                }
                if let hint {
                    Text(hint)
                        .font(.pixelify(size: 12, weight: .regular))
                        .foregroundColor(.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                }
            }
        }
    }

    private var hint: String? {
        if !canLight { return "Light the shrine before this one first" }
        if held == 0 && flightPos == nil { return "Bring hotaru to light the candles" }
        return nil
    }

    // MARK: - Lighting sequence

    /// Fly held hotaru to the unlit candles one at a time, then light the gate.
    private func lightCandles(layout: Layout) async {
        guard canLight else { return }
        try? await Task.sleep(nanoseconds: 600_000_000)

        while !isOpen && held > 0 && !Task.isCancelled {
            let target = layout.flame(of: lit)
            let mid = CGPoint(x: (layout.footer.x + target.x) / 2, y: target.y - 110)

            held -= 1
            flightPos = layout.footer
            try? await Task.sleep(nanoseconds: 30_000_000)
            withAnimation(.easeOut(duration: 0.5)) { flightPos = mid }
            try? await Task.sleep(nanoseconds: 500_000_000)
            withAnimation(.easeIn(duration: 0.45)) { flightPos = target }
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }

            flightPos = nil
            if lightCandle() {
                let index = lit
                withAnimation(.easeOut(duration: 0.25)) {
                    lit += 1
                    flashIndex = index
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            } else {
                held += 1
                break
            }
            try? await Task.sleep(nanoseconds: 450_000_000)
            withAnimation(.easeOut(duration: 0.6)) { flashIndex = nil }
        }

        guard isOpen, gateLight < 1, !Task.isCancelled else { return }
        try? await Task.sleep(nanoseconds: 300_000_000)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.easeInOut(duration: 1.2)) { gateLight = 1 }
    }

    // MARK: - Layout

    private struct Layout {
        let gate: CGPoint
        let candles: [CGPoint]
        let footer: CGPoint

        init(size: CGSize, count: Int) {
            gate = CGPoint(x: size.width / 2, y: size.height * 0.36)
            let y = size.height * 0.6
            let spacing = count > 1 ? min(64, size.width * 0.7 / CGFloat(count - 1)) : 0
            let startX = size.width / 2 - spacing * CGFloat(count - 1) / 2
            candles = (0..<count).map { CGPoint(x: startX + spacing * CGFloat($0), y: y) }
            footer = CGPoint(x: size.width / 2, y: size.height * 0.8)
        }

        /// Where a hotaru lands to light candle `i` (its flame).
        func flame(of i: Int) -> CGPoint {
            let c = candles[min(i, candles.count - 1)]
            return CGPoint(x: c.x, y: c.y + CandleView.flameOffsetY)
        }
    }
}

// MARK: - Candle

/// Placeholder pixel candle. Lit: flickering two-tone flame with a warm glow.
/// Unlit + hint: a faint pulsing lime ring where the flame would be.
private struct CandleView: View {
    let lit: Bool
    let hint: Bool
    let flash: Bool

    /// Flame center relative to the view's center.
    static let flameOffsetY: CGFloat = -21

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if lit {
                    flame
                } else if hint {
                    hintRing
                }
            }
            .frame(width: 60, height: 22)

            Rectangle()   // wick
                .fill(Color(white: 0.15))
                .frame(width: 2, height: 4)
            Rectangle()   // body
                .fill(lit ? Color(red: 1.0, green: 0.93, blue: 0.8) : Color(white: 0.32))
                .frame(width: 14, height: 34)
            Rectangle()   // base
                .fill(Color(white: lit ? 0.45 : 0.2))
                .frame(width: 22, height: 4)
        }
        .frame(width: 60, height: 64)
    }

    private var flame: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let flicker = 1 + 0.08 * sin(t * 13) + 0.05 * sin(t * 29 + 1)
            ZStack {
                Circle()
                    .fill(RadialGradient(
                        colors: [Color(red: 1.0, green: 0.72, blue: 0.38).opacity(flash ? 0.8 : 0.4), .clear],
                        center: .center, startRadius: 0, endRadius: flash ? 44 : 28))
                    .frame(width: 88, height: 88)
                Rectangle()
                    .fill(Color(red: 1.0, green: 0.55, blue: 0.15))
                    .frame(width: 8, height: 14)
                    .scaleEffect(x: 1, y: flicker, anchor: .bottom)
                Rectangle()
                    .fill(Color(red: 1.0, green: 0.92, blue: 0.5))
                    .frame(width: 4, height: 7)
                    .offset(y: 3)
                    .scaleEffect(x: 1, y: flicker, anchor: .bottom)
            }
            .offset(y: 4)
        }
        .allowsHitTesting(false)
    }

    private var hintRing: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let pulse = 0.5 + 0.5 * sin(t * 2.2)
            Circle()
                .strokeBorder(Color(red: 0.85, green: 1.0, blue: 0.25).opacity(0.15 + 0.25 * pulse),
                              style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
                .frame(width: 16 + 4 * pulse, height: 16 + 4 * pulse)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Hotaru dot

private struct HotaruDot: View {
    var body: some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.85, green: 1.0, blue: 0.25).opacity(0.25))
                .frame(width: 26, height: 26)
            Circle()
                .fill(Color(red: 0.85, green: 1.0, blue: 0.25))
                .frame(width: 10, height: 10)
        }
    }
}
