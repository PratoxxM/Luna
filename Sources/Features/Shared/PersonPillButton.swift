import SwiftUI

/// Compact horizontal circular-portrait pill (`64×64` avatar + stacked name & role)
/// styled with frameless Tier 2 smoked glass for `DetailCastSectionView` and `SearchView`.
struct PersonPillButton: View {
    nonisolated static let focusedBorderWidth: CGFloat = 2.0
    nonisolated static let focusedGlowOpacity: Double = LunaFocusStyle.cardGlowOpacity
    nonisolated static let monogramMedallionTopColor = Color(red: 52.0 / 255.0, green: 40.0 / 255.0, blue: 28.0 / 255.0)
    nonisolated static let monogramMedallionBottomColor = Color(red: 30.0 / 255.0, green: 23.0 / 255.0, blue: 16.0 / 255.0)

    nonisolated static func monogramInitials(for name: String) -> String {
        let tokens = name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
        guard let first = tokens.first?.first else { return "?" }
        if tokens.count >= 2, let last = tokens.last?.first {
            return (String(first) + String(last)).uppercased()
        }
        return String(first).uppercased()
    }

    nonisolated static func hasRealPortraitURL(_ rawProfileURL: String?) -> Bool {
        guard let raw = rawProfileURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return false
        }
        let lower = raw.lowercased()
        if lower.hasPrefix("/preview-art/") && !lower.contains("portrait") && !lower.contains("profile") {
            return false
        }
        return true
    }

    let member: TvCastMember
    let client: LunaCoreClient?
    var avatarSize: CGFloat = 64
    var compact: Bool = false
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        let usesPortrait = Self.hasRealPortraitURL(member.profileUrl)
        let profileURL = usesPortrait ? client?.resolveArtworkURL(member.profileUrl, target: .poster2x) : nil
        let role = member.character?.trimmingCharacters(in: .whitespacesAndNewlines)

        Button(action: action) {
            HStack(spacing: compact ? 14 : 16) {
                ZStack {
                    if usesPortrait, let profileURL {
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
                    } else {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Self.monogramMedallionTopColor, Self.monogramMedallionBottomColor],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )

                        Text(Self.monogramInitials(for: member.name))
                            .font(LunaTheme.Font.monogramSerif)
                            .foregroundStyle(isFocused ? LunaTheme.champagneLight : LunaTheme.pairingDigitChampagne)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
                .frame(width: avatarSize, height: avatarSize)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .strokeBorder(
                            isFocused
                                ? LunaTheme.specularRimTop.opacity(0.46)
                                : (usesPortrait ? LunaTheme.controlRestingBorderColor : LunaTheme.pairingDigitChampagne.opacity(0.28)),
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
            .padding(.vertical, compact ? 8 : 12)
            .frame(minHeight: compact ? 72 : 88)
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
