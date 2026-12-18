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
                LunaSectionHeader(title: sectionTitle, usesSerif: true)
                    .padding(.horizontal, detailGutter)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 20) {
                        ForEach(Array(members.enumerated()), id: \.offset) { index, member in
                            PersonPillButton(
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
