import SwiftUI

enum PersonHeaderFocus: Hashable {
    case kind(TvSearchKindFilter)
    case sort
}

struct PersonFilmographyHeaderView: View {
    nonisolated static let sortTrailingIconName: String = "chevron.down"

    nonisolated static func subtitleText(role: String, count: Int) -> String? {
        let trimmedRole = role.trimmingCharacters(in: .whitespacesAndNewlines)
        guard count > 0 else {
            return trimmedRole.isEmpty ? nil : trimmedRole
        }
        let countLabel = LunaCopy.titlesCount(count)
        return trimmedRole.isEmpty ? countLabel : "\(trimmedRole)\u{00A0}· \(countLabel)"
    }

    nonisolated static func filterLabel(for kind: TvSearchKindFilter) -> String {
        switch kind {
        case .all: return LunaCopy.personFilterAllTitle
        case .movie: return LunaCopy.personFilterMoviesTitle
        case .series: return LunaCopy.personFilterSeriesTitle
        case .person: return LunaCopy.searchPeopleSectionTitle
        }
    }

    let title: String
    let roleLabel: String
    let itemCount: Int
    let isLoading: Bool
    let hasItems: Bool
    @Binding var selectedKind: TvSearchKindFilter
    let selectedSort: PersonFilmographySortOption
    let focusedControl: FocusState<PersonHeaderFocus?>.Binding
    let focusNamespace: Namespace.ID
    let sortRestoreFocusNonce: Int
    let onKindChanged: @MainActor (TvSearchKindFilter) -> Void
    let onOpenSortSheet: @MainActor () -> Void
    let onMoveDown: @MainActor () -> Void

    @State private var suppressDownMoveUntil: Date = .distantPast

    var body: some View {
        let subtitle = Self.subtitleText(role: roleLabel, count: itemCount)

        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(title)
                        .font(LunaTheme.Font.titleSerif)
                        .foregroundStyle(LunaTheme.linenPrimary)
                        .lineLimit(1)

                    if isLoading && hasItems {
                        ProgressView()
                            .scaleEffect(0.8)
                    }

                    Spacer(minLength: 0)
                }

                if let subtitle {
                    Text(subtitle)
                        .font(LunaTheme.Font.subtitle.monospacedDigit())
                        .foregroundStyle(LunaTheme.sandMuted)
                        .lineLimit(1)
                }
            }

            HStack(spacing: 24) {
                LunaFilterSegmentedRail(
                    options: TvSearchKindFilter.mediaOnlyCases.map {
                        LunaSegmentedOption($0, title: Self.filterLabel(for: $0))
                    },
                    selection: selectedKind,
                    focused: focusedControl,
                    focusValue: { .kind($0) },
                    defaultFocusValue: .kind(selectedKind),
                    focusNamespace: focusNamespace
                ) { kind in
                    if selectedKind != kind {
                        selectedKind = kind
                        onKindChanged(kind)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 24)

                Button(action: onOpenSortSheet) {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(LunaTheme.Font.pillIcon)
                        Text(selectedSort.label)
                            .font(LunaTheme.Font.compactPillLabel)
                            .lineLimit(1)
                        Image(systemName: Self.sortTrailingIconName)
                            .font(LunaTheme.Font.pillIcon)
                    }
                }
                .buttonStyle(LunaFilterPillButtonStyle(isSelected: selectedSort != .popular))
                .focusEffectDisabled(true)
                .focused(focusedControl, equals: .sort)
            }
            .padding(.vertical, 6)
            .focusScope(focusNamespace)
            .focusSection()
            .onChange(of: focusedControl.wrappedValue) { _, newValue in
                if newValue != nil {
                    suppressDownMoveUntil = Date().addingTimeInterval(0.14)
                }
            }
            .lunaEntryFocusTarget(
                nonce: sortRestoreFocusNonce,
                isActive: true,
                triggerOnInitialNonZeroNonce: false,
                focus: focusedControl,
                target: { .sort },
                onTrigger: nil
            )
            .onMoveCommand { direction in
                guard direction == .down, Date() >= suppressDownMoveUntil else { return }
                onMoveDown()
            }
        }
        .padding(.top, 52)
        .padding(.horizontal, LunaTheme.horizontalGutter)
        .padding(.bottom, 16)
    }
}
