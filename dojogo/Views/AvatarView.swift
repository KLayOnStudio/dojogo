import SwiftUI

struct AvatarView: View {
    var avatarName: String = LocalStorageService.shared.getSelectedAvatar()

    var body: some View {
        AvatarSprite(name: avatarName)
            .frame(width: 72, height: 72)
            .shadow(color: .black.opacity(0.5), radius: 3, x: 0, y: 2)
    }
}

/// Any avatar, filling its frame: an OG image name, or a custom avatar code
/// (layered parts, see AvatarCatalog). Use this wherever an avatar is drawn.
struct AvatarSprite: View {
    let name: String

    var body: some View {
        if let custom = CustomAvatar(code: name) {
            CustomAvatarLayers(avatar: custom)
        } else {
            Image(name)
                .interpolation(.none)
                .resizable()
                .scaledToFit()
        }
    }
}

struct CustomAvatarLayers: View {
    let avatar: CustomAvatar

    var body: some View {
        ZStack {
            ForEach(Array(avatar.layers.enumerated()), id: \.offset) { _, layer in
                Image(layer.sprite)
                    .interpolation(.none)
                    .resizable()
                    .colorMultiply(layer.tint ?? .white)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}
