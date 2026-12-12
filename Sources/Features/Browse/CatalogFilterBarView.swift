import SwiftUI

/// Focus-isolated catalog filter & genre bar (`F-10`):
/// - Fixed left zone keeps sort trigger (`arrow.up.arrow.down`), `Lokalt`, and `Skjul sette`
///   permanently visible at `x = 90`.
/// - Right zone scrolls genre pills horizontally behind a `56 pt` trailing edge fade overlay
///   so genre chips never clip harshly against the screen edge.
struct CatalogFilterBarView: View {
    nonisolated static let trailingMaskFadeWidth: CGFloat = 56

    @Environment(\.lunaSubpageVisibility) private var subpageVisibility
    @Environment(\.lunaHandoffDismissNonce) private var handoffDismissNonce

    let categoryTitle: String
    let availableGenres: [TvGenreChip]
    @Binding var selectedSort: String
    @Binding var localOnly: Bool
    @Binding var unwatchedOnly: Bool
    @Binding var selectedGenreSlug: String?
    @Binding var selectedGenreLabel: String?
    let entryFocusNonce: Int
    let isEntryActive: Bool
    let onScrollToTop: @MainActor () -> Void
    let onMoveDown: @MainActor () -> Void
    var onFocusPresenceChanged: @MainActor (Bool) -> Void = { _ in }
    var filterRestoreFocusNonce: Int = 0
    var isFilterRestoreActive: Bool = true

    @State private var showSortSheet: Bool = false
    @State private var sortModalToken = UUID()
    @State private var lastFocusedFilterId: String = "sort-trigger"
    @State private var sortRestoreTask: Task<Void, Never>?
    @State private var suppressDownMoveUntil: Date = .distantPast
    @FocusState private var focusedFilterId: String?
    @Namespace private var filterBarFocusNamespace

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                LunaPillButton(
                    CatalogSortOption.label(for: selectedSort),
                    systemImage: "arrow.up.arrow.down",
                    isSelected: true,
                    prominence: .glassPill,
                    size: .compact
                ) {
                    showSortSheet = true
                }
                .focused($focusedFilterId, equals: "sort-trigger")
                .prefersDefaultFocus(lastFocusedFilterId == "sort-trigger", in: filterBarFocusNamespace)

                Rectangle()
                    .fill(LunaTheme.warmBorderStrong)
                    .frame(width: 1, height: 22)
                    .padding(.horizontal, 4)
                    .allowsHitTesting(false)

                LunaPillButton(
                    "Lokalt",
                    systemImage: localOnly ? "checkmark" : nil,
                    isSelected: localOnly,
                    prominence: .glassPill,
                    size: .compact
                ) {
                    localOnly.toggle()
                }
                .focused($focusedFilterId, equals: "local-only")
                .prefersDefaultFocus(lastFocusedFilterId == "local-only", in: filterBarFocusNamespace)

                LunaPillButton(
                    "Skjul sette",
                    systemImage: unwatchedOnly ? "checkmark" : nil,
                    isSelected: unwatchedOnly,
                    prominence: .glassPill,
                    size: .compact
                ) {
                    unwatchedOnly.toggle()
                }
                .focused($focusedFilterId, equals: "unwatched")
                .prefersDefaultFocus(lastFocusedFilterId == "unwatched", in: filterBarFocusNamespace)
            }
            .fixedSize(horizontal: true, vertical: false)

            if !availableGenres.isEmpty {
                Rectangle()
                    .fill(LunaTheme.warmBorderStrong)
                    .frame(width: 1, height: 22)
                    .padding(.horizontal, 4)
                    .allowsHitTesting(false)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        LunaPillButton(
                            "Alle sjangre",
                            isSelected: selectedGenreSlug == nil,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            selectedGenreSlug = nil
                            selectedGenreLabel = nil
                        }
                        .focused($focusedFilterId, equals: "genre-all")
                        .prefersDefaultFocus(lastFocusedFilterId == "genre-all", in: filterBarFocusNamespace)

                        ForEach(availableGenres) { chip in
                            let active = selectedGenreSlug == chip.slug
                            let chipFocusID = "genre-\(chip.slug)"
                            LunaPillButton(
                                chip.label,
                                isSelected: active,
                                prominence: .glassPill,
                                size: .compact
                            ) {
                                if active {
                                    selectedGenreSlug = nil
                                    selectedGenreLabel = nil
                                } else {
                                    selectedGenreSlug = chip.slug
                                    selectedGenreLabel = chip.label
                                }
                            }
                            .focused($focusedFilterId, equals: chipFocusID)
                            .prefersDefaultFocus(lastFocusedFilterId == chipFocusID, in: filterBarFocusNamespace)
                        }
                    }
                    .padding(.leading, 4)
                    .padding(.trailing, LunaTheme.horizontalGutter)
                    .padding(.vertical, 0)
                }
                .scrollClipDisabled()
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentMargins(.zero, for: .scrollContent)
                .overlay(alignment: .trailing) {
                    LinearGradient(
                        colors: [.clear, LunaTheme.canvas.opacity(0.88), LunaTheme.canvas],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: Self.trailingMaskFadeWidth)
                    .allowsHitTesting(false)
                }
            } else {
                Spacer(minLength: 0)
            }
        }
        .padding(.leading, LunaTheme.horizontalGutter)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusScope(filterBarFocusNamespace)
        .focusSection()
        .onChange(of: focusedFilterId) { oldValue, newValue in
            if let newValue {
                lastFocusedFilterId = newValue
                if let oldValue, oldValue != newValue {
                    let horizontalGuardUntil = Date().addingTimeInterval(0.14)
                    if horizontalGuardUntil > suppressDownMoveUntil {
                        suppressDownMoveUntil = horizontalGuardUntil
                    }
                }
            }
            onFocusPresenceChanged(newValue != nil)
        }
        .lunaEntryFocusTarget(
            nonce: entryFocusNonce,
            isActive: isEntryActive,
            focus: $focusedFilterId,
            target: { "sort-trigger" },
            onTrigger: {
                let entryGuardUntil = Date().addingTimeInterval(0.22)
                if entryGuardUntil > suppressDownMoveUntil {
                    suppressDownMoveUntil = entryGuardUntil
                }
                onScrollToTop()
            }
        )
        .lunaEntryFocusTarget(
            nonce: filterRestoreFocusNonce,
            isActive: isFilterRestoreActive,
            focus: $focusedFilterId,
            target: { "sort-trigger" },
            onTrigger: {
                let restoreGuardUntil = Date().addingTimeInterval(0.22)
                if restoreGuardUntil > suppressDownMoveUntil {
                    suppressDownMoveUntil = restoreGuardUntil
                }
                onScrollToTop()
            }
        )
        .onMoveCommand { direction in
            if direction == .down {
                guard Date() >= suppressDownMoveUntil else { return }
                onMoveDown()
            } else if direction == .up, isEntryActive {
                onScrollToTop()
                subpageVisibility.revealTopBar()
            }
        }
        .fullScreenCover(isPresented: $showSortSheet, onDismiss: {
            restoreFocusToSortTrigger()
        }) {
            CatalogSortPickerSheetView(
                categoryTitle: categoryTitle,
                selectedSort: selectedSort,
                onSelectSort: { nextSort in
                    showSortSheet = false
                    if selectedSort != nextSort {
                        selectedSort = nextSort
                    }
                },
                onClose: {
                    showSortSheet = false
                }
            )
            .preferredColorScheme(.dark)
        }
        .onChange(of: showSortSheet) { _, isPresented in
            if isPresented {
                subpageVisibility.enterModal(sortModalToken)
            } else {
                subpageVisibility.leaveModal(sortModalToken)
            }
        }
        .onChange(of: handoffDismissNonce) { _, _ in
            showSortSheet = false
        }
        .onDisappear {
            sortRestoreTask?.cancel()
            sortRestoreTask = nil
            subpageVisibility.leaveModal(sortModalToken)
        }
    }

    private func restoreFocusToSortTrigger() {
        lastFocusedFilterId = "sort-trigger"
        focusedFilterId = "sort-trigger"
        sortRestoreTask?.cancel()
        sortRestoreTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, !showSortSheet else { return }
            if focusedFilterId == nil {
                focusedFilterId = "sort-trigger"
            }
            try? await Task.sleep(nanoseconds: 16_000_000)
            guard !Task.isCancelled, !showSortSheet else { return }
            if focusedFilterId == nil {
                focusedFilterId = "sort-trigger"
            }
        }
    }
}

private struct CatalogSortPickerSheetView: View {
    let categoryTitle: String
    let selectedSort: String
    let onSelectSort: (String) -> Void
    let onClose: () -> Void

    @FocusState private var focusedSortID: String?
    @Namespace private var sortSheetNamespace

    var body: some View {
        LunaSheetContainer(
            title: "Sortering",
            subtitle: categoryTitle,
            width: .narrow,
            maxHeight: 680,
            onClose: onClose
        ) {
            LunaListGroup(showsSurface: false) {
                let options = CatalogSortOption.allOptions
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    let isSelected = option.id == selectedSort
                    LunaListRow(
                        title: option.label,
                        subtitle: option.subtitle,
                        isSelected: isSelected,
                        externalIsFocused: focusedSortID == option.id
                    ) {
                        onSelectSort(option.id)
                    }
                    .focused($focusedSortID, equals: option.id)
                    .prefersDefaultFocus(isSelected, in: sortSheetNamespace)

                    if index < options.count - 1 {
                        LunaListDivider()
                    }
                }
            }
            .padding(.vertical, 4)
            .defaultFocus($focusedSortID, selectedSort, priority: .userInitiated)
            .focusScope(sortSheetNamespace)
            .onAppear {
                focusedSortID = selectedSort
            }
        }
    }
}
