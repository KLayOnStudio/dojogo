import SwiftUI

struct StageNodeView: View {
    let stage: Stage
    let swings: Int
    let isUnlocked: Bool
    var litCandles: Int = 0           // north island: candles lit on a dark shrine
    var canLight: Bool = false        // north island: the next shrine in order, ready for candles
    var goalProgress: Double? = nil   // north island: 0…1 across the stage's goals (replaces swings)
    var progressText: String? = nil   // north island: e.g. "2/5" hotaru
    let onTap: () -> Void
    var championsEntry: StageChampionsEntry? = nil
    var onTapKomainu: (() -> Void)? = nil

    @State private var pulseScale: CGFloat = 1.0
    @State private var komainuGlowScale: CGFloat = 1.0
    @State private var komainuGlowTint: Color = .white

    private let size: CGFloat = 77
    private var komainuSize: CGFloat { size * 0.7 }
    private var showKomainu: Bool { championsEntry?.komainu != nil }

    private var rawProgress: Double {
        goalProgress ?? min(Double(swings) / Double(stage.swingsRequired), 1.0)
    }
    private var isCompleted: Bool { goalProgress.map { $0 >= 1 } ?? stage.isCompleted(swings: swings) }
    private var isCurrent: Bool { isUnlocked && !isCompleted }
    /// A north island shrine still waiting for its candles.
    private var isDarkShrine: Bool { !isUnlocked && stage.candlesRequired > 0 }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                // Base: faded gate (transparent look when locked/in-progress)
                Image(stage.gateSprite)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .saturation(isUnlocked ? 0.3 : (isDarkShrine ? 0 : 0.2))
                    .brightness(isDarkShrine ? -0.45 : 0)   // a dark, dim place
                    .opacity(isUnlocked ? 0.45 : (isDarkShrine ? (canLight ? 0.6 : 0.4) : 0.35))

                // Overlay: full-color gate filled from bottom by progress
                if isUnlocked && rawProgress > 0 {
                    Image(stage.gateSprite)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: size, height: size)
                        .mask(
                            VStack(spacing: 0) {
                                Color.clear
                                    .frame(height: size * (1.0 - rawProgress))
                                Color.black
                                    .frame(height: size * rawProgress)
                            }
                        )
                }

                if isCompleted {
                    Image(systemName: "checkmark")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.yellow)
                        .shadow(color: .black, radius: 2, x: 0, y: 1)
                }
            }
            .frame(width: size, height: size)
            .scaleEffect(pulseScale)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded(onTap))
            .overlay(alignment: .bottomLeading) {
                if showKomainu {
                    // Komainu — guardian of this gate, standing beside it.
                    // Tapping it shows an enlarged, centered focus view (see
                    // KomainuFocusView) rather than a small local bubble.
                    Button(action: {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            onTapKomainu?()
                        }
                    }) {
                        komainuIcon
                            .frame(width: komainuSize, height: komainuSize)
                            .scaleEffect(komainuGlowScale)
                            .colorMultiply(komainuGlowTint)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: -komainuSize)
                }
            }

            // Progress count (open), or candles waiting to be lit (dark shrine)
            if isDarkShrine {
                HStack(spacing: 4) {
                    ForEach(0..<stage.candlesRequired, id: \.self) { i in
                        VStack(spacing: 0) {
                            Rectangle()
                                .fill(i < litCandles ? Color(red: 1.0, green: 0.6, blue: 0.2) : Color.clear)
                                .frame(width: 3, height: 4)
                            Rectangle()
                                .fill(i < litCandles ? Color(red: 1.0, green: 0.93, blue: 0.8) : Color.white.opacity(0.3))
                                .frame(width: 4, height: 8)
                        }
                    }
                }
                .opacity(canLight ? 1 : 0.5)
                .shadow(color: .black, radius: 2, x: 0, y: 1)
            } else if isUnlocked {
                Text(progressText ?? "\(min(swings, stage.swingsRequired))/\(stage.swingsRequired)")
                    .font(.pixelify(size: 11, weight: .bold))
                    .foregroundColor(isCompleted ? .yellow : .white)
                    .shadow(color: .black, radius: 2, x: 0, y: 1)
            }
        }
        .onAppear {
            if isCurrent {
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    pulseScale = 1.08
                }
            }
            if showKomainu {
                withAnimation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true)) {
                    komainuGlowScale = 1.15
                    komainuGlowTint = .yellow
                }
            }
        }
    }

    @ViewBuilder
    private var komainuIcon: some View {
        if UIImage(named: "komainu") != nil {
            Image("komainu")
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "pawprint.fill")
                .font(.system(size: komainuSize * 0.55))
                .foregroundColor(.yellow)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.5))
        }
    }
}
