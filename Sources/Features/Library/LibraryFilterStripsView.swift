import SwiftUI

struct LibraryFilterStripsView: View {
    @Bindable var viewModel: LibraryViewModel
    let counts: TvLibraryCounts?
    let entryFocusNonce: Int
    let sortRestoreFocusNonce: Int
    let isEntryActive: Bool
    var onFocusPresenceChanged: @MainActor (Bool) -> Void = { _ in }
    let onScrollToTop: @MainActor () -> Void
    let onOpenSortSheet: @MainActor () -> Void
    let onFocusGridContent: @MainActor () -> Void

    @State private var sectionFilterFocusNonce: Int = 0
    @State private var tierSortFocusNonce: Int = 0
    @State private var suppressDownMoveUntil: Date = .distantPast

    var body: some View {
        VStack(alignment: .leading, spacing: LunaTokens.Layout.blockGap) {
            LibraryFilterStripView(
                counts: counts,
                activeSection: $viewModel.activeSection,
                didApplyInitialSectionFallback: $viewModel.didApplyInitialSectionFallback,
                entryFocusNonce: entryFocusNonce,
                sectionFilterFocusNonce: sectionFilterFocusNonce,
                isEntryActive: isEntryActive,
                onFocusPresenceChanged: onFocusPresenceChanged,
                onHorizontalFocusShift: {
                    extendDownMoveGuard(seconds: 0.14)
                },
                onScrollToTop: {
                    extendDownMoveGuard(seconds: 0.22)
                    onScrollToTop()
                },
                onMoveDown: {
                    tierSortFocusNonce &+= 1
                }
            )

            LibrarySecondaryFilterStripView(
                viewModel: viewModel,
                focusRequestNonce: tierSortFocusNonce,
                sortRestoreFocusNonce: sortRestoreFocusNonce,
                isEntryActive: isEntryActive,
                onFocusPresenceChanged: onFocusPresenceChanged,
                onHorizontalFocusShift: {
                    extendDownMoveGuard(seconds: 0.14)
                },
                onMoveUp: {
                    sectionFilterFocusNonce &+= 1
                },
                onOpenSortSheet: onOpenSortSheet,
                onMoveDown: {
                    guard Date() >= suppressDownMoveUntil else { return }
                    onFocusGridContent()
                }
            )
        }
    }

    private func extendDownMoveGuard(seconds: TimeInterval) {
        let candidate = Date().addingTimeInterval(seconds)
        if candidate > suppressDownMoveUntil {
            suppressDownMoveUntil = candidate
        }
    }
}

/// Focus-isolated horizontal filter pill strip so moving Siri Remote focus across library sections
/// updates only this strip's `@FocusState` (`0` re-evaluations of `LibraryHubView` / `LazyVGrid`).
private struct LibraryFilterStripView: View {
    @Environment(\.lunaSubpageVisibility) private var subpageVisibility

    let counts: TvLibraryCounts?
    @Binding var activeSection: LibraryFilterSection
    @Binding var didApplyInitialSectionFallback: Bool
    let entryFocusNonce: Int
    var sectionFilterFocusNonce: Int = 0
    let isEntryActive: Bool
    var onFocusPresenceChanged: @MainActor (Bool) -> Void = { _ in }
    var onHorizontalFocusShift: @MainActor () -> Void = {}
    let onScrollToTop: @MainActor () -> Void
    let onMoveDown: @MainActor () -> Void

    @State private var lastFocusedSection: LibraryFilterSection = .all
    @FocusState private var focusedFilterPill: LibraryFilterSection?
    @Namespace private var filterFocusNamespace

    var body: some View {
        HStack(spacing: 12) {
            ForEach(LibraryFilterSection.allCases) { section in
                sectionPill(for: section)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, LunaTheme.horizontalGutter)
        .padding(.vertical, 6)
        .focusScope(filterFocusNamespace)
        .focusSection()
        .onAppear {
            if focusedFilterPill == nil {
                lastFocusedSection = activeSection
            }
        }
        .onChange(of: activeSection) { _, newSection in
            if focusedFilterPill == nil {
                lastFocusedSection = newSection
            }
        }
        .onChange(of: focusedFilterPill) { oldValue, newValue in
            if let newValue {
                lastFocusedSection = newValue
                if let oldValue, oldValue != newValue {
                    onHorizontalFocusShift()
                }
            }
            onFocusPresenceChanged(newValue != nil)
        }
        .lunaEntryFocusTarget(
            nonce: entryFocusNonce,
            isActive: isEntryActive,
            focus: $focusedFilterPill,
            target: { activeSection },
            onTrigger: onScrollToTop
        )
        .lunaEntryFocusTarget(
            nonce: sectionFilterFocusNonce,
            isActive: isEntryActive,
            focus: $focusedFilterPill,
            target: { lastFocusedSection },
            onTrigger: {}
        )
        .onMoveCommand { direction in
            if direction == .down {
                onMoveDown()
            } else if direction == .up, isEntryActive {
                onScrollToTop()
                subpageVisibility.revealTopBar()
            }
        }
    }

    @ViewBuilder
    private func sectionPill(for section: LibraryFilterSection) -> some View {
        LunaPillButton(
            section.label,
            badgeText: section.pillBadgeText(counts: counts),
            isSelected: activeSection == section,
            prominence: .glassPill,
            size: .compact
        ) {
            didApplyInitialSectionFallback = true
            guard activeSection != section else { return }
            activeSection = section
        }
        .focused($focusedFilterPill, equals: section)
        .prefersDefaultFocus(lastFocusedSection == section, in: filterFocusNamespace)
    }
}

private struct LibrarySecondaryFilterStripView: View {
    @Bindable var viewModel: LibraryViewModel
    let focusRequestNonce: Int
    var sortRestoreFocusNonce: Int = 0
    let isEntryActive: Bool
    var onFocusPresenceChanged: @MainActor (Bool) -> Void = { _ in }
    var onHorizontalFocusShift: @MainActor () -> Void = {}
    var onMoveUp: @MainActor () -> Void = {}
    let onOpenSortSheet: @MainActor () -> Void
    let onMoveDown: @MainActor () -> Void

    @State private var lastFocusedControl: String = "media-all"
    @FocusState private var focusedControl: String?
    @Namespace private var secondaryFocusNamespace

    private var availableControlIDs: [String] {
        var ids = LibraryMediaTypeFilter.allCases.map { "media-\($0.rawValue)" }
        if viewModel.supportsTierFilters {
            ids.append(contentsOf: LibraryTierFilter.allCases.map { "tier-\($0.rawValue)" })
        } else if viewModel.supportsWatchlistFilters {
            ids.append("watchlist-hide-watched")
        }
        ids.append("sort-trigger")
        return ids
    }

    private var resolvedDefaultControlID: String {
        availableControlIDs.contains(lastFocusedControl) ? lastFocusedControl : "media-all"
    }

    var body: some View {
        HStack(spacing: 10) {
            ForEach(LibraryMediaTypeFilter.allCases) { mediaType in
                let controlID = "media-\(mediaType.rawValue)"
                LunaPillButton(
                    mediaType.label,
                    isSelected: viewModel.selectedMediaType == mediaType,
                    prominence: .glassPill,
                    size: .compact
                ) {
                    guard viewModel.selectedMediaType != mediaType else { return }
                    viewModel.selectedMediaType = mediaType
                }
                .focused($focusedControl, equals: controlID)
                .prefersDefaultFocus(resolvedDefaultControlID == controlID, in: secondaryFocusNamespace)
            }

            if viewModel.supportsTierFilters {
                stripDivider

                ForEach(LibraryTierFilter.allCases) { tier in
                    let controlID = "tier-\(tier.rawValue)"
                    let badge = viewModel.count(for: tier).map(String.init)
                    LunaPillButton(
                        tier.label,
                        badgeText: badge,
                        isSelected: viewModel.selectedTier == tier,
                        prominence: .glassPill,
                        size: .compact
                    ) {
                        guard viewModel.selectedTier != tier else { return }
                        viewModel.selectedTier = tier
                    }
                    .focused($focusedControl, equals: controlID)
                    .prefersDefaultFocus(resolvedDefaultControlID == controlID, in: secondaryFocusNamespace)
                }
            } else if viewModel.supportsWatchlistFilters {
                stripDivider

                LunaPillButton(
                    LunaCopy.libraryHideWatchedLabel,
                    systemImage: viewModel.hideWatchedInWatchlist ? "eye.slash.fill" : "eye",
                    isSelected: viewModel.hideWatchedInWatchlist,
                    prominence: .glassPill,
                    size: .compact
                ) {
                    viewModel.hideWatchedInWatchlist.toggle()
                }
                .focused($focusedControl, equals: "watchlist-hide-watched")
                .prefersDefaultFocus(resolvedDefaultControlID == "watchlist-hide-watched", in: secondaryFocusNamespace)
            }

            stripDivider

            LunaPillButton(
                viewModel.activeSortOption.label,
                systemImage: "arrow.up.arrow.down",
                isSelected: viewModel.activeSortOption != .recent,
                prominence: .glassPill,
                size: .compact
            ) {
                onOpenSortSheet()
            }
            .focused($focusedControl, equals: "sort-trigger")
            .prefersDefaultFocus(resolvedDefaultControlID == "sort-trigger", in: secondaryFocusNamespace)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, LunaTheme.horizontalGutter)
        .padding(.vertical, 4)
        .focusScope(secondaryFocusNamespace)
        .focusSection()
        .onChange(of: focusedControl) { oldValue, newValue in
            if let newValue {
                lastFocusedControl = newValue
                if let oldValue, oldValue != newValue {
                    onHorizontalFocusShift()
                }
            }
            onFocusPresenceChanged(newValue != nil)
        }
        .lunaEntryFocusTarget(
            nonce: focusRequestNonce,
            isActive: isEntryActive,
            focus: $focusedControl,
            target: { resolvedDefaultControlID },
            onTrigger: {}
        )
        .lunaEntryFocusTarget(
            nonce: sortRestoreFocusNonce,
            isActive: isEntryActive,
            triggerOnInitialNonZeroNonce: false,
            focus: $focusedControl,
            target: { "sort-trigger" },
            onTrigger: nil
        )
        .onMoveCommand { direction in
            if direction == .down {
                onMoveDown()
            } else if direction == .up {
                onMoveUp()
            }
        }
    }

    private var stripDivider: some View {
        Rectangle()
            .fill(LunaTheme.warmBorderStrong)
            .frame(width: 1, height: 22)
            .padding(.horizontal, 4)
            .allowsHitTesting(false)
    }
}
