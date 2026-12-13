import SwiftUI

struct DetailCastSectionView: View {
    let castMembers: [TvCastMember]
    let client: LunaCoreClient?
    let detailGutter: CGFloat
    var sectionTitle: String = LunaCopy.castSectionTitle
    var onSelectCastMember: ((TvCastMember) -> Void)? = nil

    @Namespace private var castFocusNamespace

    private static let avatarSize: CGFloat = 64

    var body: some View {
        let members = Array(castMembers.prefix(12))
        if !members.isEmpty {
            VStack(alignment: .leading, spacing: LunaTokens.Layout.headerGap) {
                LunaSectionHeader(title: sectionTitle)
                    .padding(.horizontal, detailGutter)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 20) {
                        ForEach(Array(members.enumerated()), id: \.offset) { index, member in
                            CastMemberPillButton(
                                member: member,
                                client: client,
                                avatarSize: Self.avatarSize
                            ) {
                                onSelectCastMember?(member)
                            }
                            .prefersDefaultFocus(index == 0, in: castFocusNamespace)
                        }
                    }
                    .padding(.horizontal, detailGutter)
                    .padding(.vertical, 10)
                }
                .contentMargins(.zero, for: .scrollContent)
                .scrollClipDisabled()
                .lunaTrailingEdgeFade(width: 96, verticalBleed: 64, leadingBleed: 48)
                .focusScope(castFocusNamespace)
                .focusSection()
            }
        }
    }
}

private struct CastMemberPillButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let member: TvCastMember
    let client: LunaCoreClient?
    let avatarSize: CGFloat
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
            .scaleEffect((isFocused && !reduceMotion) ? LunaFocusStyle.cardScale : 1.0)
            .animation(LunaFocusStyle.spring(reduceMotion: reduceMotion), value: isFocused)
            .transaction { $0.animation = nil }
        }
        .lunaChromelessButton(Capsule())
        .focused($isFocused)
        .accessibilityLabel(
            member.character.map { "\(member.name), \($0)" } ?? member.name
        )
    }
}
