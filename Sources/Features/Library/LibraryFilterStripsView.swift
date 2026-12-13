import SwiftUI

struct LibraryFilterStripsView: View {
    @Bindable var viewModel: LibraryViewModel
    let storage: TvLibraryStorageSummary?
    let entryFocusNonce: Int
    let sortRestoreFocusNonce: Int
    let isEntryActive: Bool
    var onFocusPresenceChanged: @MainActor (Bool) -> Void = { _ in }
    let onScrollToTop: @MainActor () -> Void
    let onOpenSortSheet: @MainActor () -> Void
    let onFocusGridContent: @MainActor () -> Void

    @State private var sectionTabFocusNonce: Int = 0
    @State private var tierSortFocusNonce: Int = 0
    @State private var jumpToSortFromWatchlistNonce: Int = 0
    @State private var suppressDownMoveUntil: Date = .distantPast

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            LibrarySectionTabsHeaderRow(
                storage: storage,
                activeSection: $viewModel.activeSection,
                didApplyInitialSectionFallback: $viewModel.didApplyInitialSectionFallback,
                entryFocusNonce: entryFocusNonce,
                sectionTabFocusNonce: sectionTabFocusNonce,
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
                    if viewModel.supportsTierFilters {
                        tierSortFocusNonce &+= 1
                    } else {
                        guard Date() >= suppressDownMoveUntil else { return }
                        onFocusGridContent()
                    }
                },
                onMoveRightPastEnd: {
                    jumpToSortFromWatchlistNonce &+= 1
                }
            )

            LibrarySecondaryFilterStripView(
                viewModel: viewModel,
                focusRequestNonce: tierSortFocusNonce,
                sortRestoreFocusNonce: sortRestoreFocusNonce,
                jumpToSortNonce: jumpToSortFromWatchlistNonce,
                isEntryActive: isEntryActive,
                onFocusPresenceChanged: onFocusPresenceChanged,
                onHorizontalFocusShift: {
                    extendDownMoveGuard(seconds: 0.14)
                },
                onMoveUp: {
                    sectionTabFocusNonce &+= 1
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

private struct LibrarySectionTabsHeaderRow: View {
    @Environment(\.lunaSubpageVisibility) private var subpageVisibility

    let storage: TvLibraryStorageSummary?
    @Binding var activeSection: LibraryFilterSection
    @Binding var didApplyInitialSectionFallback: Bool
    let entryFocusNonce: Int
    var sectionTabFocusNonce: Int = 0
    let isEntryActive: Bool
    var onFocusPresenceChanged: @MainActor (Bool) -> Void = { _ in }
    var onHorizontalFocusShift: @MainActor () -> Void = {}
    let onScrollToTop: @MainActor () -> Void
    let onMoveDown: @MainActor () -> Void
    let onMoveRightPastEnd: @MainActor () -> Void

    @State private var lastFocusedSection: LibraryFilterSection = .movies
    @FocusState private var focusedSectionTab: LibraryFilterSection?
    @Namespace private var sectionTabsNamespace

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 24) {
                HStack(spacing: 24) {
                    ForEach(LibraryFilterSection.allCases) { section in
                        LunaUnderlineTabButton(
                            title: section.label,
                            isActive: activeSection == section
                        ) {
                            didApplyInitialSectionFallback = true
                            guard activeSection != section else { return }
                            activeSection = section
                        }
                        .focused($focusedSectionTab, equals: section)
                        .prefersDefaultFocus(lastFocusedSection == section, in: sectionTabsNamespace)
                    }
                }
                .focusScope(sectionTabsNamespace)
                .focusSection()

                Spacer(minLength: 24)

                if let storage, storage.nvme != nil || storage.archive != nil {
                    LibraryStorageCapacityCard(storage: storage)
                        .padding(.bottom, 10)
                }
            }
            .padding(.horizontal, LunaTheme.horizontalGutter)

            Rectangle()
                .fill(LunaTheme.warmBorderSubtle)
                .frame(height: 1)
                .padding(.horizontal, LunaTheme.horizontalGutter)
        }
        .onAppear {
            if focusedSectionTab == nil {
                lastFocusedSection = activeSection
            }
        }
        .onChange(of: activeSection) { _, newSection in
            if focusedSectionTab == nil {
                lastFocusedSection = newSection
            }
        }
        .onChange(of: focusedSectionTab) { oldValue, newValue in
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
            focus: $focusedSectionTab,
            target: { activeSection },
            onTrigger: onScrollToTop
        )
        .lunaEntryFocusTarget(
            nonce: sectionTabFocusNonce,
            isActive: isEntryActive,
            focus: $focusedSectionTab,
            target: { lastFocusedSection },
            onTrigger: {}
        )
        .onMoveCommand { direction in
            if direction == .down {
                onMoveDown()
            } else if direction == .right, focusedSectionTab == .watchlist {
                onMoveRightPastEnd()
            } else if direction == .up, isEntryActive {
                onScrollToTop()
                subpageVisibility.revealTopBar()
            }
        }
    }
}

private struct LibrarySecondaryFilterStripView: View {
    @Bindable var viewModel: LibraryViewModel
    let focusRequestNonce: Int
    var sortRestoreFocusNonce: Int = 0
    var jumpToSortNonce: Int = 0
    let isEntryActive: Bool
    var onFocusPresenceChanged: @MainActor (Bool) -> Void = { _ in }
    var onHorizontalFocusShift: @MainActor () -> Void = {}
    var onMoveUp: @MainActor () -> Void = {}
    let onOpenSortSheet: @MainActor () -> Void
    let onMoveDown: @MainActor () -> Void

    @State private var lastFocusedControl: String = "tier-all"
    @FocusState private var focusedControl: String?
    @Namespace private var secondaryFocusNamespace

    private var availableControlIDs: [String] {
        var ids: [String] = []
        if viewModel.supportsTierFilters {
            ids.append(contentsOf: LibraryTierFilter.allCases.map { "tier-\($0.rawValue)" })
        }
        ids.append("sort-trigger")
        return ids
    }

    private var resolvedDefaultControlID: String {
        if availableControlIDs.contains(lastFocusedControl) {
            return lastFocusedControl
        }
        return availableControlIDs.first ?? "sort-trigger"
    }

    var body: some View {
        HStack(spacing: 12) {
            if viewModel.supportsTierFilters {
                HStack(spacing: 10) {
                    ForEach(LibraryTierFilter.allCases) { tier in
                        let controlID = "tier-\(tier.rawValue)"
                        let count = viewModel.count(for: tier)
                        LunaPillButton(
                            tier.pillTitle(count: count),
                            systemImage: tier == .nvme ? "bolt.fill" : nil,
                            isSelected: viewModel.selectedTier == tier,
                            emphasizedSelection: true,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            guard viewModel.selectedTier != tier else { return }
                            viewModel.selectedTier = tier
                        }
                        .focused($focusedControl, equals: controlID)
                        .prefersDefaultFocus(resolvedDefaultControlID == controlID, in: secondaryFocusNamespace)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            Spacer(minLength: 16)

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
        }
        .padding(.horizontal, LunaTheme.horizontalGutter)
        .padding(.vertical, 2)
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
        .lunaEntryFocusTarget(
            nonce: jumpToSortNonce,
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
}
