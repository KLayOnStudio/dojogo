// LogCatchView.swift
// DojoGo - After a forest session: catch the logs you cut in your NIMOTSU
//
// The logs cut this session fall slowly from the top, one after another, tumbling.
// The player slides the NIMOTSU bag along the bottom (drag anywhere) to catch them;
// arrows show how until the bag first moves. The first two fall straight into the
// bag's starting spot, so even a player who doesn't move keeps some. Each catch
// nudges the bag. Missed logs are lost. Calls onDone with the number caught.

import SwiftUI

struct LogCatchView: View {
    let count: Int
    let onDone: (_ caught: Int) -> Void

    private struct Falling: Identifiable {
        let id: Int
        let x: CGFloat          // 0…1 across the screen
        let start: Date
        var done = false
        var caught = false
    }

    @State private var logs: [Falling] = []
    @State private var bagX: CGFloat = 0.5      // 0…1
    @State private var dragStartX: CGFloat?
    @State private var hasMoved = false
    @State private var caught = 0
    @State private var nudge = false
    @State private var finished = false
    @State private var began = Date()

    private static let fallSpeed: CGFloat = 0.22     // screen heights per second: slow
    private static let spawnEvery: Double = 1.3
    private static let bagSize: CGFloat = 88
    private static let logSize: CGFloat = 48

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let bagY = size.height - max(geo.safeAreaInsets.bottom, 20) - 70
            TimelineView(.animation) { tl in
                let now = tl.date
                ZStack {
                    LinearGradient(colors: [Color(red: 0.08, green: 0.12, blue: 0.09),
                                            Color(red: 0.03, green: 0.05, blue: 0.04)],
                                   startPoint: .top, endPoint: .bottom)

                    VStack(spacing: 6) {
                        Text("CATCH YOUR LOGS")
                            .font(.pixelify(size: 22, weight: .bold))
                            .foregroundColor(.white)
                        HStack(spacing: 6) {
                            Image("logSprite").interpolation(.none).resizable().frame(width: 24, height: 24)
                            Text("\(caught) / \(count)")
                                .font(.pixelify(size: 16, weight: .bold))
                                .foregroundColor(Color(red: 0.86, green: 0.66, blue: 0.42))
                        }
                    }
                    .position(x: size.width / 2, y: max(geo.safeAreaInsets.top, 20) + 60)

                    // Falling logs
                    ForEach(logs.filter { !$0.done }) { log in
                        let t = CGFloat(now.timeIntervalSince(log.start))
                        let y = -Self.logSize + t * Self.fallSpeed * size.height
                        Image("logSprite")
                            .interpolation(.none)
                            .resizable()
                            .frame(width: Self.logSize, height: Self.logSize)
                            .rotationEffect(.degrees(Double(t) * 70 * (log.id % 2 == 0 ? 1 : -1)))
                            .position(x: log.x * size.width, y: y)
                    }

                    // The bag, with arrows until it first moves
                    ZStack {
                        if !hasMoved {
                            let pulse = 0.5 + 0.5 * sin(now.timeIntervalSinceReferenceDate * 4)
                            HStack(spacing: Self.bagSize + 24) {
                                Image(systemName: "arrowtriangle.left.fill").font(.system(size: 24))
                                Image(systemName: "arrowtriangle.right.fill").font(.system(size: 24))
                            }
                            .foregroundColor(.yellow.opacity(0.5 + 0.5 * pulse))
                            Text("SLIDE TO CATCH")
                                .font(.pixelify(size: 12, weight: .bold))
                                .foregroundColor(.white.opacity(0.8))
                                .offset(y: Self.bagSize / 2 + 18)
                        }
                        Image("furoshikiSprite")
                            .interpolation(.none)
                            .resizable()
                            .frame(width: Self.bagSize, height: Self.bagSize)
                            .scaleEffect(nudge ? 1.18 : 1)
                    }
                    .position(x: bagX * size.width, y: bagY)
                }
                .onChange(of: now) { _, now in step(now: now, size: size, bagY: bagY) }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if dragStartX == nil { dragStartX = bagX }
                    let x = (dragStartX ?? bagX) + v.translation.width / size.width
                    let margin = Self.bagSize / 2 / size.width
                    bagX = min(1 - margin, max(margin, x))
                    if abs(v.translation.width) > 8 { hasMoved = true }
                }
                .onEnded { _ in dragStartX = nil })
        }
        .ignoresSafeArea()
        .onAppear { began = Date() }
    }

    /// Spawn on schedule, catch or drop logs that reach the bag, finish when all are down.
    private func step(now: Date, size: CGSize, bagY: CGFloat) {
        guard !finished else { return }
        // Spawn: one every spawnEvery seconds; the first two fall right into the bag's start spot
        let due = min(count, Int(now.timeIntervalSince(began) / Self.spawnEvery) + 1)
        while logs.count < due {
            let i = logs.count
            let x: CGFloat = i < 2 ? 0.5 : 0.15 + 0.7 * CGFloat((i * 7919 + 13) % 100) / 100
            logs.append(Falling(id: i, x: x, start: now))
        }
        for i in logs.indices where !logs[i].done {
            let y = -Self.logSize + CGFloat(now.timeIntervalSince(logs[i].start)) * Self.fallSpeed * size.height
            if y >= bagY - Self.bagSize * 0.3 && !logs[i].caught {
                let reach = (Self.bagSize + Self.logSize) / 2 / size.width
                if abs(logs[i].x - bagX) < reach {
                    logs[i].caught = true
                    logs[i].done = true
                    caught += 1
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    withAnimation(.spring(response: 0.18, dampingFraction: 0.4)) { nudge = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { nudge = false }
                    }
                }
            }
            if y > size.height + Self.logSize { logs[i].done = true }
        }
        if logs.count == count && logs.allSatisfy(\.done) {
            finished = true
            let n = caught
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { onDone(n) }
        }
    }
}
