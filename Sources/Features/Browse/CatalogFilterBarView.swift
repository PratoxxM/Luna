import SwiftUI

/// Focus-isolated single-row two-zone catalog filter & genre bar (`1740 pt` max content width):
/// - Left zone: `[Sjanger: Alle ▾]` sheet trigger + hairline divider + 3–4 compact quick genre chips.
/// - Right zone (anchored): `[● Lokalt]`, `[Skjul sette]`, and `[↑↓ Sortering]`.
struct CatalogFilterBarView: View {
    private static let priorityQuickSlugs = ["norsk", "drama", "krim", "sci-fi"]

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

    @State private var showGenreSheet: Bool = false
    @State private var showSortSheet: Bool = false
    @State private var genreModalToken = UUID()
    @State private var sortModalToken = UUID()
    @State private var lastFocusedFilterId: String?
    @State private var restoreFocusTask: Task<Void, Never>?
    @State private var suppressDownMoveUntil: Date = .distantPast
    @FocusState private var focusedFilterId: String?
    @Namespace private var filterBarFocusNamespace

    nonisolated static func quickGenreChips(
        from availableGenres: [TvGenreChip],
        maxCount: Int = 4
    ) -> [TvGenreChip] {
        guard maxCount > 0, !availableGenres.isEmpty else { return [] }
        var picked: [TvGenreChip] = []
        var usedSlugs: Set<String> = []
        for prioritySlug in priorityQuickSlugs {
            if let match = availableGenres.first(where: { $0.slug.lowercased() == prioritySlug }),
               usedSlugs.insert(match.slug).inserted {
                picked.append(match)
                if picked.count >= maxCount { return picked }
            }
        }
        for chip in availableGenres where usedSlugs.insert(chip.slug).inserted {
            picked.append(chip)
            if picked.count >= maxCount { break }
        }
        return picked
    }

    nonisolated static func compactGenreLabel(_ rawLabel: String, slug: String) -> String {
        switch slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "norsk": return "Norsk"
        case "drama": return "Drama"
        case "krim": return "Krim"
        case "sci-fi": return "Sci-Fi"
        case "thriller": return "Thriller"
        case "action": return "Action"
        case "komedie": return "Komedie"
        default: return LunaCopy.localizedGenreLabel(rawLabel)
        }
    }

    nonisolated static func genreTriggerTitle(
        selectedGenreSlug: String?,
        selectedGenreLabel: String?,
        availableGenres: [TvGenreChip]
    ) -> String {
        guard let slug = selectedGenreSlug?.trimmingCharacters(in: .whitespacesAndNewlines),
              !slug.isEmpty else {
            return "Sjanger: Alle"
        }
        if let chip = availableGenres.first(where: { $0.slug.lowercased() == slug.lowercased() }) {
            return "Sjanger: \(compactGenreLabel(chip.label, slug: chip.slug))"
        }
        if let selectedGenreLabel, !selectedGenreLabel.isEmpty {
            return "Sjanger: \(compactGenreLabel(selectedGenreLabel, slug: slug))"
        }
        return "Sjanger: \(compactGenreLabel(slug, slug: slug))"
    }

    private var defaultEntryFocusID: String {
        availableGenres.isEmpty ? "local-only" : "genre-trigger"
    }

    var body: some View {
        let quickGenres = Self.quickGenreChips(from: availableGenres)

        HStack(spacing: 12) {
            if !availableGenres.isEmpty {
                HStack(spacing: 10) {
                    LunaPillButton(
                        Self.genreTriggerTitle(
                            selectedGenreSlug: selectedGenreSlug,
                            selectedGenreLabel: selectedGenreLabel,
                            availableGenres: availableGenres
                        ),
                        isSelected: selectedGenreSlug != nil,
                        prominence: .glassPill,
                        size: .compact,
                        trailingSystemImage: "chevron.down"
                    ) {
                        showGenreSheet = true
                    }
                    .focused($focusedFilterId, equals: "genre-trigger")
                    .prefersDefaultFocus(
                        (lastFocusedFilterId ?? defaultEntryFocusID) == "genre-trigger",
                        in: filterBarFocusNamespace
                    )

                    if !quickGenres.isEmpty {
                        Rectangle()
                            .fill(LunaTheme.warmBorderStrong)
                            .frame(width: 1, height: 22)
                            .padding(.horizontal, 4)
                            .allowsHitTesting(false)

                        ForEach(quickGenres) { chip in
                            let active = selectedGenreSlug == chip.slug
                            let chipFocusID = "genre-\(chip.slug)"
                            let localizedFull = LunaCopy.localizedGenreLabel(chip.label)
                            LunaPillButton(
                                Self.compactGenreLabel(chip.label, slug: chip.slug),
                                isSelected: active,
                                prominence: .glassPill,
                                size: .compact
                            ) {
                                if active {
                                    selectedGenreSlug = nil
                                    selectedGenreLabel = nil
                                } else {
                                    selectedGenreSlug = chip.slug
                                    selectedGenreLabel = localizedFull
                                }
                            }
                            .focused($focusedFilterId, equals: chipFocusID)
                            .prefersDefaultFocus(
                                lastFocusedFilterId == chipFocusID,
                                in: filterBarFocusNamespace
                            )
                        }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            Spacer(minLength: 16)

            HStack(spacing: 10) {
                LunaPillButton(
                    "Lokalt",
                    isSelected: localOnly,
                    prominence: .glassPill,
                    size: .compact,
                    leadingDotColor: localOnly ? LunaTheme.amber : LunaTheme.muted
                ) {
                    localOnly.toggle()
                }
                .focused($focusedFilterId, equals: "local-only")
                .prefersDefaultFocus(
                    (lastFocusedFilterId ?? defaultEntryFocusID) == "local-only",
                    in: filterBarFocusNamespace
                )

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
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, LunaTheme.horizontalGutter)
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
            target: { defaultEntryFocusID },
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
            target: { defaultEntryFocusID },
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
        .fullScreenCover(isPresented: $showGenreSheet, onDismiss: {
            restoreFocus(to: "genre-trigger", modalOpen: { showGenreSheet || showSortSheet })
        }) {
            CatalogGenrePickerSheetView(
                categoryTitle: categoryTitle,
                availableGenres: availableGenres,
                selectedGenreSlug: selectedGenreSlug,
                onSelectGenre: { nextSlug, nextLabel in
                    showGenreSheet = false
                    selectedGenreSlug = nextSlug
                    selectedGenreLabel = nextLabel
                },
                onClose: {
                    showGenreSheet = false
                }
            )
            .preferredColorScheme(.dark)
            .presentationBackground(.clear)
        }
        .fullScreenCover(isPresented: $showSortSheet, onDismiss: {
            restoreFocus(to: "sort-trigger", modalOpen: { showGenreSheet || showSortSheet })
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
            .presentationBackground(.clear)
        }
        .onChange(of: showGenreSheet) { _, isPresented in
            if isPresented {
                subpageVisibility.enterModal(genreModalToken)
            } else {
                subpageVisibility.leaveModal(genreModalToken)
            }
        }
        .onChange(of: showSortSheet) { _, isPresented in
            if isPresented {
                subpageVisibility.enterModal(sortModalToken)
            } else {
                subpageVisibility.leaveModal(sortModalToken)
            }
        }
        .onChange(of: handoffDismissNonce) { _, _ in
            showGenreSheet = false
            showSortSheet = false
        }
        .onDisappear {
            restoreFocusTask?.cancel()
            restoreFocusTask = nil
            subpageVisibility.leaveModal(genreModalToken)
            subpageVisibility.leaveModal(sortModalToken)
        }
    }

    private func restoreFocus(to targetID: String, modalOpen: @escaping @MainActor () -> Bool) {
        lastFocusedFilterId = targetID
        focusedFilterId = targetID
        restoreFocusTask?.cancel()
        restoreFocusTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled, !modalOpen() else { return }
            if focusedFilterId == nil {
                focusedFilterId = targetID
            }
            try? await Task.sleep(nanoseconds: 16_000_000)
            guard !Task.isCancelled, !modalOpen() else { return }
            if focusedFilterId == nil {
                focusedFilterId = targetID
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
