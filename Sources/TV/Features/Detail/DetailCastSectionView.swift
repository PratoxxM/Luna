import SwiftUI

struct DetailCastSectionView: View {
    let castMembers: [TvCastMember]
    let client: LunaCoreClient?
    let detailGutter: CGFloat
    var sectionTitle: String = LunaCopy.castSectionTitle
    var focusRequestNonce: Int = 0
    var onMoveUp: (@MainActor () -> Void)? = nil
    var onSelectCastMember: ((TvCastMember) -> Void)? = nil

    @FocusState private var focusedCastIndex: Int?
    @State private var lastSelectedIndex: Int = 0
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
                                lastSelectedIndex = index
                                onSelectCastMember?(member)
                            }
                            .focused($focusedCastIndex, equals: index)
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
                .onMoveCommand { direction in
                    if direction == .up, let onMoveUp {
                        onMoveUp()
                    }
                }
                .lunaEntryFocusTarget(
                    nonce: focusRequestNonce,
                    isActive: true,
                    triggerOnInitialNonZeroNonce: false,
                    focus: $focusedCastIndex,
                    target: { min(lastSelectedIndex, members.count - 1) }
                )
            }
        }
    }
}
