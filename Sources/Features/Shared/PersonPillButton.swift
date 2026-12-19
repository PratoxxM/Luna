import SwiftUI

/// Compact horizontal circular-portrait pill (`64×64` avatar + stacked name & role)
/// styled with frameless Tier 2 smoked glass for `DetailCastSectionView` and `SearchView`.
struct PersonPillButton: View {
    nonisolated static let focusedBorderWidth: CGFloat = 2.0
    nonisolated static let focusedGlowOpacity: Double = LunaFocusStyle.cardGlowOpacity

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
                    LunaTheme.surfacePanel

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
                        .strokeBorder(
                            isFocused ? LunaTheme.specularRimTop.opacity(0.42) : LunaTheme.controlRestingBorderColor,
                            lineWidth: isFocused ? 1.0 : LunaTheme.topLitBorderWidth
                        )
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
                            .foregroundStyle(isFocused ? LunaTheme.sandMuted : LunaTheme.sandMuted.opacity(0.82))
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
            .background {
                if isFocused {
                    Capsule().fill(LunaTheme.primaryCTAFocusedMahoganyGradient)
                } else {
                    Capsule().fill(LunaTheme.secondaryRestingFill)
                }
            }
            .overlay {
                Capsule()
                    .strokeBorder(
                        isFocused ? LunaTheme.cardSpecularFocusRimGradient : LunaTheme.controlRestingRimGradient,
                        lineWidth: isFocused ? Self.focusedBorderWidth : LunaTheme.topLitBorderWidth
                    )
                    .allowsHitTesting(false)
            }
            .shadow(
                color: isFocused ? .clear : LunaFocusStyle.restingCardShadowColor,
                radius: LunaFocusStyle.restingCardShadowRadius,
                x: 0,
                y: LunaFocusStyle.restingCardShadowY
            )
            .lunaTwoLayerFocusLift(
                isFocused: isFocused,
                scale: LunaFocusStyle.cardScale,
                glowColor: LunaTheme.cardFocusHaloColor,
                glowOpacity: Self.focusedGlowOpacity,
                glowBlur: LunaFocusStyle.cardGlowBlur,
                dropShadowColor: LunaFocusStyle.cardDropShadowColor,
                dropShadowRadius: LunaFocusStyle.cardDropShadowRadius,
                dropShadowY: LunaFocusStyle.cardDropShadowY
            )
        }
        .lunaChromelessButton(Capsule())
        .focused($isFocused)
        .accessibilityLabel(
            member.character.map { "\(member.name), \($0)" } ?? member.name
        )
    }
}
