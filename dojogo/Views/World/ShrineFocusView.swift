// ShrineFocusView.swift
// DojoGo - A north island stage, close up: entering a gate on the map opens this
//
// Dark (locked): the torii in shadow with its unlit candles before it, and the
// price below as icons only (full bottle → candle). Bottles are used from
// NIMOTSU, which stays at hand below: holding a full bottle, the bag glows and
// tapping the candle points to it; confirming a bottle there (✓) sends it flying
// from the bag to light the candle. Without one, the candle shakes and one
// short line says how to fill a bottle.
// Lit: the gate glows and a rolled scroll waits at its base, glowing. Tapping it
// unrolls the stage's instructions, its goals and HAJIME. ✕ goes back to the map.
// Based on the a47f98d prototype.

import SwiftUI

struct ShrineFocusView: View {
    let stage: Stage
    let canLight: Bool                  // the stage before this one is completed
    let previousSwings: Int             // swings done at the stage before (for "complete it first")
    let swingsHere: Int
    let hotaruHere: Int                 // hotaru formed at this stage
    var logsCut = 0                     // forest: logs ever cut (its goal: clear the way)
    let bagPoint: CGPoint               // NIMOTSU in the nav bar: where bottles fly from
    let lightRequest: Int               // bumped when a bottle is confirmed in NIMOTSU
    let onNudgeBag: () -> Void
    let lightCandle: () -> Bool         // persist one candle (spends a bottle); false if it couldn't
    let onHajime: () -> Void
    let onDismiss: () -> Void

    @State private var lit: Int
    @State private var hotaru: Int
    @State private var flightPos: CGPoint?
    @State private var flashIndex: Int?
    @State private var gateLight: Double   // 0 dark → 1 lit
    @State private var isLighting = false
    @State private var shake: CGFloat = 0
    @State private var hint: String?
    @State private var scrollOpen: CGFloat = 0   // 0 rolled → 1 unrolled

    private static let amber = Color(red: 1.0, green: 0.72, blue: 0.38)
    private static let lime = Color(red: 0.85, green: 1.0, blue: 0.25)
    private static let gateSize: CGFloat = 170

    init(stage: Stage, canLight: Bool, previousSwings: Int = 0, initialLit: Int, hotaruHeld: Int,
         swingsHere: Int, hotaruHere: Int, logsCut: Int = 0, bagPoint: CGPoint, lightRequest: Int,
         onNudgeBag: @escaping () -> Void, lightCandle: @escaping () -> Bool, onHajime: @escaping () -> Void,
         onDismiss: @escaping () -> Void) {
        self.stage = stage
        self.canLight = canLight
        self.previousSwings = previousSwings
        self.swingsHere = swingsHere
        self.hotaruHere = hotaruHere
        self.logsCut = logsCut
        self.bagPoint = bagPoint
        self.lightRequest = lightRequest
        self.onNudgeBag = onNudgeBag
        self.lightCandle = lightCandle
        self.onHajime = onHajime
        self.onDismiss = onDismiss
        _lit = State(initialValue: initialLit)
        _hotaru = State(initialValue: hotaruHeld)
        _gateLight = State(initialValue: initialLit >= stage.candlesRequired ? 1 : 0)
    }

    private var isOpen: Bool { lit >= stage.candlesRequired }
    private var hasBottle: Bool { hotaru >= HotaruEconomy.perBottle }
    private var litFraction: Double {
        stage.candlesRequired == 0 ? 1 : Double(lit) / Double(stage.candlesRequired)
    }

    var body: some View {
        GeometryReader { geo in
            let layout = Layout(size: geo.size, count: stage.candlesRequired)
            ZStack {
                Color.black.opacity(0.9)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        // Tapping the dark rolls the scroll back up
                        if scrollOpen > 0 { withAnimation(.easeInOut(duration: 0.35)) { scrollOpen = 0 } }
                    }

                // Warmth gathers behind the gate as candles are lit
                RadialGradient(colors: [Self.amber.opacity(0.1 + 0.3 * max(litFraction, gateLight)), .clear],
                               center: .center, startRadius: 0, endRadius: 220)
                    .frame(width: 440, height: 440)
                    .position(layout.gate)
                    .allowsHitTesting(false)

                Text(stage.name)
                    .font(.pixelify(size: 26, weight: .bold))
                    .foregroundColor(.white.opacity(0.35 + 0.65 * gateLight))
                    .position(x: layout.gate.x, y: layout.gate.y - Self.gateSize / 2 - 30)

                Group {
                    if stage.id == Stage.forest.id {
                        // The forest stage: its pines, enlarged
                        ForestPinesView(px: 8)
                    } else if stage.id == 105 {
                        // The volcano stage, enlarged
                        VolcanoPlaceholderView(px: 9)
                    } else {
                        Image(stage.gateSprite)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                    }
                }
                .frame(width: Self.gateSize, height: Self.gateSize)
                .brightness(-0.55 * (1 - gateLight))
                .saturation(0.1 + 0.9 * gateLight)
                .opacity(0.5 + 0.5 * gateLight)
                .position(layout.gate)

                ForEach(0..<stage.candlesRequired, id: \.self) { i in
                    let isNext = i == lit && !isOpen
                    CandleView(
                        lit: i < lit,
                        hint: isNext && canLight && hasBottle && !isLighting,
                        flash: flashIndex == i
                    )
                    .offset(x: isNext ? shake : 0)
                    .contentShape(Rectangle())
                    .onTapGesture { if isNext { tapCandle() } }
                    .position(layout.candles[i])
                }

                if let p = flightPos {
                    GlowingKeepsake(sprite: "bottleSprite", size: BottleArt.size(pointsPerPixel: 4.0 / 3), strong: true)
                        .position(p)
                        .allowsHitTesting(false)
                }

                if !isOpen {
                    price
                        .position(layout.footer)
                } else if gateLight >= 1 {
                    StageScroll(stage: stage, swings: swingsHere, hotaru: hotaruHere, logsCut: logsCut,
                                open: scrollOpen, onHajime: onHajime)
                        .onTapGesture {
                            guard scrollOpen == 0 else { return }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.easeOut(duration: 0.5)) { scrollOpen = 1 }
                        }
                        .position(x: layout.footer.x, y: layout.scrollTop + StageScroll.height(open: scrollOpen) / 2)
                        .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }

                // Back to the map
                Button(action: onDismiss) {
                    Text("✕")
                        .font(.pixelify(size: 22, weight: .bold))
                        .foregroundColor(.white.opacity(0.8))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .position(x: geo.size.width - 34, y: 30)
            }
            .onChange(of: lightRequest) { _, _ in
                guard canLight, hasBottle, !isOpen, !isLighting else { return }
                hint = nil
                Task { await lightNextCandle(layout: layout) }
            }
            #if DEBUG
            .task { await runDebugLaunchOptions(layout: layout) }
            #endif
        }
        .transition(.opacity.combined(with: .scale(scale: 0.9)))
    }

    #if DEBUG
    /// Simulator testing (see MainMapView's -autoShrine):
    ///   -autoCandle  tap the candle 1.5 s after entering, then (with a full bottle)
    ///                light it as if the bottle was confirmed in NIMOTSU
    ///   -autoScroll  unroll the scroll once the gate is lit
    private func runDebugLaunchOptions(layout: Layout) async {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-autoCandle") && !isOpen {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            tapCandle()
            if canLight && hasBottle {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                await lightNextCandle(layout: layout)
            }
        }
        if args.contains("-autoScroll") {
            while gateLight < 1 { try? await Task.sleep(nanoseconds: 200_000_000) }
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            withAnimation(.easeOut(duration: 0.5)) { scrollOpen = 1 }
        }
    }
    #endif

    // MARK: - Price (locked)

    /// Full bottle → candle as icons (the bottle dim when none is held), and always a
    /// line saying what's needed: the shrine before this one, or how full the bottle is.
    /// A tap that can't light brightens it (`hint`).
    private var price: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                BottleIcon(fill: 1, glow: hasBottle)
                    .opacity(hasBottle ? 1 : 0.35)
                Text("→")
                    .font(.pixelify(size: 20, weight: .bold))
                    .foregroundColor(.white.opacity(0.5))
                HStack(spacing: 4) {
                    Image("candleSprite")
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 12, height: 28)
                    Text("×\(stage.candlesRequired - lit)")
                        .font(.pixelify(size: 16, weight: .bold))
                        .foregroundColor(.white.opacity(0.7))
                }
            }
            .opacity(canLight ? 1 : 0.4)

            // The first shrine teaches the full message; later shrines only show the
            // reason briefly after a tap that can't light (players know by then)
            VStack(spacing: 6) {
                Text(statusLine)
                    .font(.pixelify(size: 13, weight: .bold))
                    .foregroundColor(.white.opacity(hint != nil ? 1 : 0.8))
                if canLight && !hasBottle {
                    HStack(spacing: 6) {
                        Image("hotaruSprite")
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 64.0 / 3, height: 64.0 / 3)
                        Text("\(hotaru % HotaruEconomy.perBottle) / \(HotaruEconomy.perBottle)")
                            .font(.pixelify(size: 14, weight: .bold))
                            .foregroundColor(Self.lime)
                    }
                }
                Text(statusDetail)
                    .font(.pixelify(size: 11, weight: .regular))
                    .foregroundColor(.white.opacity(hint != nil ? 0.85 : 0.55))
            }
            .multilineTextAlignment(.center)
            .frame(width: 270)
            .scaleEffect(hint != nil ? 1.04 : 1)
            .opacity(teaches || hint != nil ? 1 : 0)
        }
    }

    /// The first shrine on the island explains itself; later ones don't.
    private var teaches: Bool { stage.id == Stage.northIslandStages.first?.id }

    /// Why this shrine can't be lit yet (or how to light it).
    private var statusLine: String {
        if !canLight { return "Complete \(previousStageName) first" }
        if !hasBottle { return "Each candle needs a full bottle of hotaru" }
        return "Tap the candle to light it"
    }

    private var statusDetail: String {
        if !canLight {
            let need = stage.previousNorthStage?.goals.compactMap { goal -> Int? in
                if case .swings(let n) = goal { return n } else { return nil }
            }.first
            return need.map { "\(min(previousSwings, $0)) / \($0) swings there" } ?? "Stages here open in order."
        }
        if !hasBottle { return "Train at an open stage to fill a bottle." }
        return "Then use a full bottle from NIMOTSU."
    }

    private var previousStageName: String {
        guard let i = Stage.northIslandStages.firstIndex(of: stage), i > 0 else { return "the shrine before this one" }
        return Stage.northIslandStages[i - 1].name
    }

    // MARK: - Lighting

    /// The candle itself doesn't take bottles: with one to spend it points to
    /// NIMOTSU; without one it shakes and says how to get one.
    private func tapCandle() {
        guard !isLighting else { return }
        if canLight && hasBottle {
            hint = nil
            onNudgeBag()
            return
        }
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        withAnimation(.spring(response: 0.15, dampingFraction: 0.2)) { shake = 8 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { shake = 0 }
        }
        withAnimation(.easeOut(duration: 0.3)) { hint = statusLine }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation(.easeOut(duration: 0.5)) { hint = nil }
        }
    }

    /// One full bottle flies from NIMOTSU to the candle's wick and lights it;
    /// when it's the last candle, the gate lights and the scroll appears.
    @MainActor
    private func lightNextCandle(layout: Layout) async {
        isLighting = true
        defer { isLighting = false }
        let target = layout.flame(of: lit)
        let mid = CGPoint(x: (bagPoint.x + target.x) / 2, y: target.y - 110)

        hotaru -= HotaruEconomy.perBottle
        flightPos = bagPoint
        try? await Task.sleep(nanoseconds: 30_000_000)
        withAnimation(.easeOut(duration: 0.5)) { flightPos = mid }
        try? await Task.sleep(nanoseconds: 500_000_000)
        withAnimation(.easeIn(duration: 0.45)) { flightPos = target }
        try? await Task.sleep(nanoseconds: 450_000_000)

        flightPos = nil
        guard lightCandle() else {
            hotaru += HotaruEconomy.perBottle
            return
        }
        let index = lit
        withAnimation(.easeOut(duration: 0.25)) {
            lit += 1
            flashIndex = index
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        try? await Task.sleep(nanoseconds: 450_000_000)
        withAnimation(.easeOut(duration: 0.6)) { flashIndex = nil }

        guard isOpen else { return }
        try? await Task.sleep(nanoseconds: 300_000_000)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.easeInOut(duration: 1.2)) { gateLight = 1 }
    }

    // MARK: - Layout

    private struct Layout {
        let gate: CGPoint
        let candles: [CGPoint]
        let footer: CGPoint
        /// Where the scroll's top roller sits once the stage is lit.
        let scrollTop: CGFloat

        init(size: CGSize, count: Int) {
            gate = CGPoint(x: size.width / 2, y: size.height * 0.27)
            let y = size.height * 0.47
            let spacing = count > 1 ? min(64, size.width * 0.7 / CGFloat(count - 1)) : 0
            let startX = size.width / 2 - spacing * CGFloat(count - 1) / 2
            candles = (0..<count).map { CGPoint(x: startX + spacing * CGFloat($0), y: y) }
            footer = CGPoint(x: size.width / 2, y: size.height * 0.66)
            scrollTop = size.height * 0.56
        }

        /// Where a bottle lands to light candle `i` (its flame).
        func flame(of i: Int) -> CGPoint {
            let c = candles[min(i, candles.count - 1)]
            return CGPoint(x: c.x, y: c.y + CandleView.flameOffsetY)
        }
    }
}

// MARK: - Scroll

/// The lit stage's instructions on a hanging scroll (placeholder pixel art).
/// Rolled: a glowing roll to tap. Unrolled: pace, how hotaru form, the goals
/// with progress, and HAJIME.
private struct StageScroll: View {
    let stage: Stage
    let swings: Int
    let hotaru: Int
    var logsCut = 0
    let open: CGFloat
    let onHajime: () -> Void

    static let width: CGFloat = 250
    static let paperHeight: CGFloat = 172
    static let rollerHeight: CGFloat = 12
    static func height(open: CGFloat) -> CGFloat { rollerHeight * 2 + paperHeight * open }

    private static let paper = Color(red: 0.93, green: 0.87, blue: 0.72)
    private static let ink = Color(red: 0.22, green: 0.16, blue: 0.12)
    private static let wood = Color(red: 0.42, green: 0.25, blue: 0.14)
    private static let lime = Color(red: 0.85, green: 1.0, blue: 0.25)

    var body: some View {
        VStack(spacing: 0) {
            roller
            ZStack(alignment: .top) {
                Self.paper
                content
                    .padding(.top, 14)
            }
            .frame(width: Self.width - 16, height: Self.paperHeight)
            .mask(alignment: .top) { Rectangle().frame(height: Self.paperHeight * open) }
            .frame(height: Self.paperHeight * open, alignment: .top)
            roller
        }
        .background(alignment: .center) {
            if open == 0 { glow }
        }
        .contentShape(Rectangle())
    }

    private var roller: some View {
        HStack(spacing: 0) {
            Rectangle().fill(Self.wood.opacity(0.8)).frame(width: 8, height: 8)
            Rectangle().fill(Self.paper.opacity(0.9)).frame(height: Self.rollerHeight)
                .overlay(Rectangle().fill(Self.wood.opacity(0.35)).frame(height: 2), alignment: .bottom)
            Rectangle().fill(Self.wood.opacity(0.8)).frame(width: 8, height: 8)
        }
        .frame(width: Self.width)
    }

    /// A slow warm pulse that says "tap me" while the scroll is rolled.
    private var glow: some View {
        TimelineView(.animation) { timeline in
            let pulse = 0.5 + 0.5 * sin(timeline.date.timeIntervalSinceReferenceDate * 2.4)
            Ellipse()
                .fill(RadialGradient(colors: [Color(red: 1, green: 0.85, blue: 0.5).opacity(0.25 + 0.35 * pulse), .clear],
                                     center: .center, startRadius: 0, endRadius: Self.width * 0.6))
                .frame(width: Self.width * 1.3, height: 70)
        }
        .allowsHitTesting(false)
    }

    private var content: some View {
        VStack(spacing: 8) {
            Text("\(stage.name) · \(stage.subtitle)")
                .font(.pixelify(size: 14, weight: .bold))
            VStack(spacing: 4) {
                Text(paceLine)
                Text(stage.id == Stage.forest.id ? "A straight cut = 1 log" : "3 clean strikes in a row = 1 hotaru")
            }
            .font(.pixelify(size: 11, weight: .regular))
            .opacity(0.85)

            if stage.id == Stage.forest.id {
                // The forest's goal: cut enough logs to clear a path up to the volcano
                HStack(spacing: 6) {
                    Text("Clear a path")
                    Text("\(min(logsCut, WorldLayout.northPathCost)) / \(WorldLayout.northPathCost) logs")
                        .font(.pixelify(size: 12, weight: .bold))
                        .foregroundColor(logsCut >= WorldLayout.northPathCost ? Color(red: 0.25, green: 0.5, blue: 0.1) : Self.ink)
                }
                .font(.pixelify(size: 12, weight: .regular))
            }

            VStack(spacing: 4) {
                ForEach(Array(stage.goals.enumerated()), id: \.offset) { _, goal in
                    let p = stage.progress(of: goal, swings: swings, hotaru: hotaru)
                    HStack(spacing: 6) {
                        Text(goalLine(goal))
                        Text("\(p.have) / \(p.need)")
                            .font(.pixelify(size: 12, weight: .bold))
                            .foregroundColor(p.have >= p.need ? Color(red: 0.25, green: 0.5, blue: 0.1) : Self.ink)
                    }
                }
            }
            .font(.pixelify(size: 12, weight: .regular))

            Button(action: onHajime) {
                Text("HAJIME!")
                    .font(.pixelify(size: 16, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 30)
                    .padding(.vertical, 8)
                    .background(Color.red)
                    .overlay(RoundedRectangle(cornerRadius: 0).stroke(Self.ink, lineWidth: 2))
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .foregroundColor(Self.ink)
        .multilineTextAlignment(.center)
        .frame(width: Self.width - 36)
    }

    private var paceLine: String {
        let c = stage.cueConfig
        if c.useRandomInterval {
            return "Shifting cues, \(Self.seconds(c.randomRangeMin))–\(Self.seconds(c.randomRangeMax)) s"
        }
        return "Steady cues, every \(Self.seconds(c.interSwingSec)) s"
    }

    private func goalLine(_ goal: Stage.Goal) -> String {
        switch goal {
        case .hotaru: return "Gather hotaru here"
        case .swings: return "Swing here"
        }
    }

    private static func seconds(_ s: Double) -> String {
        s == s.rounded() ? String(Int(s)) : String(format: "%.1f", s)
    }
}

// MARK: - Candles

/// Placeholder pixel candle. Lit: flickering two-tone flame with a warm glow.
/// Ready to light: a pulsing lime ring where the flame would be.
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
                .strokeBorder(Color(red: 0.85, green: 1.0, blue: 0.25).opacity(0.3 + 0.5 * pulse),
                              style: StrokeStyle(lineWidth: 1.5, dash: [2, 3]))
                .frame(width: 16 + 6 * pulse, height: 16 + 6 * pulse)
        }
        .allowsHitTesting(false)
    }
}
