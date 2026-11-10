// AvatarCatalog.swift
// DojoGo - Custom avatars: layered parts, saved as a short code
//
// A custom avatar picks one item per slot and is saved in the profile's avatar
// field (VARCHAR(50)) as "c1:" + two base-36 characters per slot, in
// AvatarSlot order, e.g. "c1:00000100000100". Every device ships the same parts
// and rebuilds the avatar from the code. The OG avatars (kendoka…) stay plain
// image names.
//
// Items are either a grey sprite tinted with a color (skin, plain tenugui, gi
// and hakama colors) or a full-color sprite (later: patterned tenugui, special
// gi). Item codes are stable: never reuse or renumber one, only add. A code or
// slot this app doesn't know (from a newer version) falls back to the default.
// Placeholder layers come from tools/make_avatar_layers.py.

import SwiftUI

/// Code order — append new slots (bogu: men, dō, kote, tare) at the end, never reorder.
enum AvatarSlot: Int, CaseIterable {
    case skin, eyes, brows, mouth, hair, hairColor, tenugui, gi, hakama
}

struct AvatarItem: Identifiable {
    let code: Int
    /// The layer image; nil draws nothing (no brows, shaved, no tenugui).
    let sprite: String?
    /// Multiplies a grey sprite; nil keeps a sprite's own colors.
    var tint: Color? = nil
    /// Earned, not free (e.g. a patterned tenugui as a reward). Unlocking isn't built yet.
    var reward: String? = nil
    var id: Int { code }
}

enum AvatarCatalog {
    private static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255)
    }

    /// Dyed cloth shared by gi and hakama (and plain tenugui).
    private static let indigo: UInt32 = 0x34407A, navy: UInt32 = 0x26304F
    private static let black: UInt32 = 0x2A2A2E, white: UInt32 = 0xF4F2EA

    static func items(for slot: AvatarSlot) -> [AvatarItem] {
        switch slot {
        case .skin:
            // Human tones (codes 0–4), then non-human: mint, light purple, light blue (5–7)
            return [0xF2DDC8, 0xE8C09A, 0xC99168, 0x8D5A3B, 0x5C3A26,
                    0xBDEBD2, 0xD6C6F2, 0xC2DEF7].enumerated().map {
                AvatarItem(code: $0.offset, sprite: "avatarBody", tint: rgb($0.element))
            }
        case .eyes:
            return (0...3).map { AvatarItem(code: $0, sprite: "avatarEyes\($0)") }
        case .brows:
            return (0...3).map { AvatarItem(code: $0, sprite: $0 == 0 ? nil : "avatarBrows\($0)") }
        case .mouth:
            return (0...3).map { AvatarItem(code: $0, sprite: "avatarMouth\($0)") }
        case .hair:
            return (0...3).map { AvatarItem(code: $0, sprite: $0 == 0 ? nil : "avatarHair\($0)") }
        case .hairColor:
            // Tints the hair sprite (see CustomAvatar.layers)
            return [0x2A2522, 0x4A3222, 0x7A5234, 0xD8B46A, 0xA8A8A8].enumerated().map {
                AvatarItem(code: $0.offset, sprite: nil, tint: rgb($0.element))
            }
        case .tenugui:
            let none = AvatarItem(code: 0, sprite: nil)
            let colors: [UInt32] = [0xFFFDEF, indigo, 0xC8383A, 0x3E7CC8, 0x4C9A5A, 0xE8C24A, black, 0xE88BA8]
            return [none] + colors.enumerated().map {
                AvatarItem(code: $0.offset + 1, sprite: "avatarTenugui", tint: rgb($0.element))
            }
        case .gi:
            return [0x776CD9, indigo, navy, black, white].enumerated().map {
                AvatarItem(code: $0.offset, sprite: "avatarGi", tint: rgb($0.element))
            }
        case .hakama:
            return [0x5951A6, indigo, navy, black, white].enumerated().map {
                AvatarItem(code: $0.offset, sprite: "avatarHakama", tint: rgb($0.element))
            }
        }
    }

    /// What a player can pick now: free items (rewards come later).
    static func available(for slot: AvatarSlot) -> [AvatarItem] {
        items(for: slot).filter { $0.reward == nil }
    }

    /// The OG look: lilac gi and hakama, white tenugui.
    static func defaultCode(for slot: AvatarSlot) -> Int {
        slot == .tenugui ? 1 : 0
    }
}

struct CustomAvatar: Equatable {
    static let prefix = "c1:"
    private(set) var picks: [AvatarSlot: Int]

    static let `default` = CustomAvatar(picks: Dictionary(uniqueKeysWithValues:
        AvatarSlot.allCases.map { ($0, AvatarCatalog.defaultCode(for: $0)) }))

    static func isCustom(_ avatarName: String) -> Bool { avatarName.hasPrefix(prefix) }

    init(picks: [AvatarSlot: Int]) { self.picks = picks }

    /// nil for an OG avatar name.
    init?(code: String) {
        guard code.hasPrefix(Self.prefix) else { return nil }
        let body = Array(code.dropFirst(Self.prefix.count))
        var picks = CustomAvatar.default.picks
        for slot in AvatarSlot.allCases {
            let i = slot.rawValue * 2
            guard i + 1 < body.count, let v = Int(String(body[i...i + 1]), radix: 36) else { continue }
            picks[slot] = v
        }
        self.picks = picks
    }

    var code: String {
        Self.prefix + AvatarSlot.allCases.map { slot in
            let s = String(picks[slot] ?? 0, radix: 36)
            return s.count == 1 ? "0" + s : s
        }.joined()
    }

    /// The picked item, or the slot's default if this app doesn't have it.
    func item(_ slot: AvatarSlot) -> AvatarItem {
        let items = AvatarCatalog.items(for: slot)
        return items.first { $0.code == picks[slot] }
            ?? items.first { $0.code == AvatarCatalog.defaultCode(for: slot) }!
    }

    mutating func pick(_ item: AvatarItem, for slot: AvatarSlot) { picks[slot] = item.code }

    /// Layers to draw, bottom to top: (sprite, tint). The tenugui sits over the hair.
    var layers: [(sprite: String, tint: Color?)] {
        var out: [(String, Color?)] = []
        func add(_ slot: AvatarSlot, tint: Color? = nil) {
            let it = item(slot)
            if let s = it.sprite { out.append((s, tint ?? it.tint)) }
        }
        add(.skin)
        add(.hakama)
        add(.gi)
        out.append(("avatarHands", nil))
        add(.eyes)
        add(.brows)
        add(.mouth)
        add(.hair, tint: item(.hairColor).tint)
        add(.tenugui)
        return out
    }
}
