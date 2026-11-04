// AvatarBuilderView.swift
// DojoGo - Make a custom avatar: a live preview over one row per part
//
// Shapes (eyes, brows, mouth, hair) cycle with ◀ ▶; colors (skin, hair, tenugui,
// gi, hakama) are swatches. Only free items show for now (rewards come later).
// SAVE hands back the avatar's code (see AvatarCatalog).

import SwiftUI

struct AvatarBuilderView: View {
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var avatar: CustomAvatar

    init(initial: CustomAvatar = .default, onSave: @escaping (String) -> Void) {
        self.onSave = onSave
        _avatar = State(initialValue: initial)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Button("CANCEL") { dismiss() }
                        .font(.pixelifyBodyBold)
                        .foregroundColor(.gray)
                    Spacer()
                    Text("CUSTOM AVATAR")
                        .font(.pixelifyBodyBold)
                        .foregroundColor(.white)
                    Spacer()
                    Button("SAVE") {
                        onSave(avatar.code)
                        dismiss()
                    }
                    .font(.pixelifyBodyBold)
                    .foregroundColor(.yellow)
                }
                .padding(20)

                CustomAvatarLayers(avatar: avatar)
                    .frame(width: 160, height: 160)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(Color.gray.opacity(0.15))

                ScrollView {
                    VStack(spacing: 18) {
                        section("FACE") {
                            swatches(.skin)
                            cycler("EYES", .eyes)
                            cycler("BROWS", .brows)
                            cycler("MOUTH", .mouth)
                        }
                        section("HAIR") {
                            cycler("STYLE", .hair)
                            swatches(.hairColor)
                        }
                        section("TENUGUI") { swatches(.tenugui) }
                        section("GI") { swatches(.gi) }
                        section("HAKAMA") { swatches(.hakama) }
                    }
                    .padding(20)
                }
            }
        }
    }

    // MARK: - Rows

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.pixelify(size: 11, weight: .bold))
                .foregroundColor(.gray)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// ◀ n / N ▶ through a shape slot's items.
    private func cycler(_ label: String, _ slot: AvatarSlot) -> some View {
        let items = AvatarCatalog.available(for: slot)
        let index = items.firstIndex { $0.code == avatar.item(slot).code } ?? 0
        return HStack(spacing: 12) {
            Text(label)
                .font(.pixelify(size: 12, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 64, alignment: .leading)
            arrow("◀") { avatar.pick(items[(index - 1 + items.count) % items.count], for: slot) }
            Text("\(index + 1) / \(items.count)")
                .font(.pixelify(size: 12))
                .foregroundColor(.gray)
                .frame(width: 50)
            arrow("▶") { avatar.pick(items[(index + 1) % items.count], for: slot) }
        }
    }

    private func arrow(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol)
                .font(.pixelifyBody)
                .foregroundColor(.white)
                .frame(width: 36, height: 32)
                .background(Color.gray.opacity(0.3))
                .overlay(Rectangle().stroke(Color.white.opacity(0.4), lineWidth: 1))
        }
    }

    /// A row of color swatches; an item without a sprite (no tenugui) shows as a crossed box.
    private func swatches(_ slot: AvatarSlot) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(AvatarCatalog.available(for: slot)) { item in
                    let selected = avatar.item(slot).code == item.code
                    Button(action: { avatar.pick(item, for: slot) }) {
                        ZStack {
                            if let tint = item.tint {
                                Rectangle().fill(tint)
                            } else {
                                Text("✕")
                                    .font(.pixelify(size: 14, weight: .bold))
                                    .foregroundColor(.gray)
                            }
                        }
                        .frame(width: 34, height: 34)
                        .overlay(Rectangle().stroke(selected ? Color.yellow : Color.white.opacity(0.3),
                                                    lineWidth: selected ? 3 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
        }
    }
}
