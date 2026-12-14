import SwiftUI

/// Compact horizontal circular-portrait pill (`64×64` avatar + stacked name & role)
/// shared between `DetailCastSectionView` and `SearchView`.
struct PersonPillButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                        .strokeBorder(LunaTheme.warmBorderStrong, lineWidth: 1.0)
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(member.name)
                        .font(LunaTheme.Font.subtitle.weight(.semibold))
                        .foregroundStyle(LunaTheme.linen)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if let role, !role.isEmpty {
                        Text(role)
                            .font(LunaTheme.Font.badge)
                            .foregroundStyle(isFocused ? LunaTheme.moonlight : LunaTheme.muted)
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
            .background(
                Capsule().fill(isFocused ? LunaTheme.surfaceSelected : LunaTheme.surface)
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isFocused ? LunaTheme.amber : LunaTheme.warmBorderStrong,
                        lineWidth: isFocused ? LunaFocusStyle.borderWidth : 1.0
                    )
                    .allowsHitTesting(false)
            )
            .scaleEffect(reduceMotion ? 1.0 : LunaFocusStyle.scaleEffect(for: .card, isFocused: isFocused))
            .animation(LunaFocusStyle.spring(reduceMotion: reduceMotion), value: isFocused)
        }
        .lunaChromelessButton(Capsule())
        .focused($isFocused)
        .accessibilityLabel(
            member.character.map { "\(member.name), \($0)" } ?? member.name
        )
    }
}
