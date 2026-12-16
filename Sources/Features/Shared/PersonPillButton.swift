import SwiftUI

/// Compact horizontal circular-portrait pill (`64×64` avatar + stacked name & role)
/// styled with frameless Tier 2 smoked glass for `DetailCastSectionView` and `SearchView`.
struct PersonPillButton: View {
    let member: TvCastMember
    let client: LunaCoreClient?
    var avatarSize: CGFloat = 64
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        let profileURL = client?.resolveArtworkURL(member.profileUrl, target: .poster2x)
        let role = member.character?.trimmingCharacters(in: .whitespacesAndNewlines)

        Button(action: action) {
            HStack(spacing: 16) {
                ZStack {
                    LunaTheme.surfaceRaised

                    CachedArtworkView(
                        url: profileURL,
                        client: client,
                        maxPixelSize: 180,
                        placeholderSymbol: "person.fill",
                        contentMode: .fill
                    )
                    .equatable()
                    .frame(width: avatarSize, height: avatarSize)
                    .clipShape(Circle())
                }
                .frame(width: avatarSize, height: avatarSize)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .strokeBorder(LunaTheme.topLitBorderGradient, lineWidth: LunaTheme.topLitBorderWidth)
                        .allowsHitTesting(false)
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(member.name)
                        .font(LunaTheme.Font.subtitle.weight(.semibold))
                        .foregroundStyle(LunaTheme.linenPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if let role, !role.isEmpty {
                        Text(role)
                            .font(LunaTheme.Font.badge)
                            .foregroundStyle(isFocused ? LunaTheme.sandMuted : LunaTheme.sandMuted.opacity(0.72))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 24)
            .padding(.vertical, 12)
            .frame(minHeight: 88)
            .frame(maxWidth: 440, alignment: .leading)
            .lunaSmokedSurface(
                isCapsule: true,
                baseOpacity: isFocused ? 0.86 : LunaSmokedBadge.defaultBaseOpacity,
                specularOpacity: isFocused ? 0.09 : LunaSmokedBadge.defaultSpecularOpacity
            )
            .overlay {
                if isFocused {
                    Capsule()
                        .fill(LunaTheme.champagneLight.opacity(0.16))
                        .allowsHitTesting(false)
                    Capsule()
                        .strokeBorder(LunaTheme.champagneLight.opacity(0.42), lineWidth: 1.0)
                        .allowsHitTesting(false)
                }
            }
            .lunaTwoLayerFocusLift(isFocused: isFocused, scale: LunaFocusStyle.cardScale)
        }
        .lunaChromelessButton(Capsule())
        .focused($isFocused)
        .accessibilityLabel(
            member.character.map { "\(member.name), \($0)" } ?? member.name
        )
    }
}
