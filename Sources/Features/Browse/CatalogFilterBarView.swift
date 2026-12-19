import SwiftUI

/// Focus-isolated single-row two-zone catalog filter bar (`80 pt` margin, zero vertical dividers):
/// - Left zone: `[Sjanger: Alle ⌄]` + independent `[Norsk]` AND-toggle + dynamic `[× Nullstill]`.
/// - Right zone (anchored): `[• Lokalt]`, `[Skjul sette]`, and `[⇅ Sortering]`.
struct CatalogFilterBarView: View {
    @Environment(\.lunaSubpageVisibility) private var subpageVisibility
    @Environment(\.lunaHandoffDismissNonce) private var handoffDismissNonce

    let categoryTitle: String
    let availableGenres: [TvGenreChip]
    @Binding var selectedSort: String
    @Binding var localOnly: Bool
    @Binding var unwatchedOnly: Bool
    @Binding var norskOnly: Bool
    @Binding var selectedGenreSlug: String?
    @Binding var selectedGenreLabel: String?
    var genreCounts: [String: CatalogGenreCount] = [:]
    var allGenresTitleCount: CatalogGenreCount? = nil
    var resultCountText: String? = nil
    let entryFocusNonce: Int
    let isEntryActive: Bool
    let onScrollToTop: @MainActor () -> Void
    let onMoveDown: @MainActor () -> Void
    var onFocusPresenceChanged: @MainActor (Bool) -> Void = { _ in }
    var onLoadGenreCounts: @MainActor () async -> Void = {}
    var onResetFilters: @MainActor () -> Void = {}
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

    nonisolated static let showsLocalBulletDot: Bool = false
    nonisolated static let localIconName: String = "internaldrive"
    nonisolated static let norskIconName: String = "globe"
    nonisolated static let sortTrailingIconName: String = "chevron.down"

    nonisolated static func formattedResultCount(count: Int, hasMore: Bool) -> String? {
        guard count > 0 else { return nil }
        return hasMore ? "\(count)+ titler" : LunaCopy.titlesCount(count)
    }

    nonisolated static func hideWatchedIconName(unwatchedOnly: Bool) -> String {
        unwatchedOnly ? "eye.slash.fill" : "eye.slash"
    }

    nonisolated static func compactGenreLabel(_ rawLabel: String, slug: String) -> String {
        switch slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "norsk": return "Norsk"
        case "drama": return "Drama"
        case "krim": return "Krim"
        case "sci-fi": return "Sci-Fi"
        case "thriller": return "Spenning"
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

    nonisolated static func hasActiveFilters(
        selectedGenreSlug: String?,
        norskOnly: Bool,
        localOnly: Bool,
        unwatchedOnly: Bool
    ) -> Bool {
        selectedGenreSlug != nil || norskOnly || localOnly || unwatchedOnly
    }

    private var realGenres: [TvGenreChip] {
        availableGenres.filter { !CatalogBrowseViewModel.isNorwegianGenreChip($0) }
    }

    private var defaultEntryFocusID: String {
        realGenres.isEmpty ? "norsk-only" : "genre-trigger"
    }

    var body: some View {
        let isAnyFilterActive = Self.hasActiveFilters(
            selectedGenreSlug: selectedGenreSlug,
            norskOnly: norskOnly,
            localOnly: localOnly,
            unwatchedOnly: unwatchedOnly
        )

        HStack(spacing: 12) {
            HStack(spacing: 10) {
                if !realGenres.isEmpty {
                    Button {
                        showGenreSheet = true
                    } label: {
                        HStack(spacing: 8) {
                            Text(
                                Self.genreTriggerTitle(
                                    selectedGenreSlug: selectedGenreSlug,
                                    selectedGenreLabel: selectedGenreLabel,
                                    availableGenres: realGenres
                                )
                            )
                            .font(LunaTheme.Font.compactPillLabel.monospacedDigit())
                            .lineLimit(1)

                            Image(systemName: "chevron.down")
                                .font(LunaTheme.Font.pillIcon)
                        }
                    }
                    .buttonStyle(LunaFilterPillButtonStyle(isSelected: selectedGenreSlug != nil))
                    .focusEffectDisabled(true)
                    .focused($focusedFilterId, equals: "genre-trigger")
                    .prefersDefaultFocus(
                        (lastFocusedFilterId ?? defaultEntryFocusID) == "genre-trigger",
                        in: filterBarFocusNamespace
                    )
                    .accessibilityAddTraits(selectedGenreSlug != nil ? [.isSelected] : [])
                }

                Button {
                    norskOnly.toggle()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: Self.norskIconName)
                            .font(LunaTheme.Font.pillIcon)
                        Text("Norsk")
                            .font(LunaTheme.Font.compactPillLabel)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(LunaFilterPillButtonStyle(isSelected: norskOnly))
                .focusEffectDisabled(true)
                .focused($focusedFilterId, equals: "norsk-only")
                .prefersDefaultFocus(
                    (lastFocusedFilterId ?? defaultEntryFocusID) == "norsk-only",
                    in: filterBarFocusNamespace
                )
                .accessibilityAddTraits(norskOnly ? [.isSelected] : [])

                if isAnyFilterActive {
                    Button {
                        lastFocusedFilterId = defaultEntryFocusID
                        focusedFilterId = defaultEntryFocusID
                        onResetFilters()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "xmark")
                                .font(LunaTheme.Font.pillIcon)
                            Text("Nullstill")
                                .font(LunaTheme.Font.compactPillLabel)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(LunaFilterPillButtonStyle(isSelected: false))
                    .focusEffectDisabled(true)
                    .focused($focusedFilterId, equals: "reset-filters")
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 16)

            HStack(spacing: 10) {
                Button {
                    localOnly.toggle()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: Self.localIconName)
                            .font(LunaTheme.Font.pillIcon)
                        Text("Lokalt")
                            .font(LunaTheme.Font.compactPillLabel)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(LunaFilterPillButtonStyle(isSelected: localOnly))
                .focusEffectDisabled(true)
                .focused($focusedFilterId, equals: "local-only")
                .prefersDefaultFocus(lastFocusedFilterId == "local-only", in: filterBarFocusNamespace)
                .accessibilityAddTraits(localOnly ? [.isSelected] : [])

                Button {
                    unwatchedOnly.toggle()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: Self.hideWatchedIconName(unwatchedOnly: unwatchedOnly))
                            .font(LunaTheme.Font.pillIcon)
                        Text(LunaCopy.libraryHideWatchedLabel)
                            .font(LunaTheme.Font.compactPillLabel)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(LunaFilterPillButtonStyle(isSelected: unwatchedOnly))
                .focusEffectDisabled(true)
                .focused($focusedFilterId, equals: "unwatched")
                .prefersDefaultFocus(lastFocusedFilterId == "unwatched", in: filterBarFocusNamespace)
                .accessibilityAddTraits(unwatchedOnly ? [.isSelected] : [])

                Button {
                    showSortSheet = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(LunaTheme.Font.pillIcon)
                        Text(CatalogSortOption.label(for: selectedSort))
                            .font(LunaTheme.Font.compactPillLabel)
                            .lineLimit(1)
                        Image(systemName: Self.sortTrailingIconName)
                            .font(LunaTheme.Font.pillIcon)
                    }
                }
                .buttonStyle(LunaFilterPillButtonStyle(isSelected: selectedSort != CatalogSortOption.defaultSortId))
                .focusEffectDisabled(true)
                .focused($focusedFilterId, equals: "sort-trigger")
                .prefersDefaultFocus(lastFocusedFilterId == "sort-trigger", in: filterBarFocusNamespace)

                if let resultCountText, !resultCountText.isEmpty {
                    Text(resultCountText)
                        .font(LunaTheme.Font.caption.monospacedDigit())
                        .foregroundStyle(LunaTheme.sandMuted.opacity(0.76))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.leading, 6)
                }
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
                availableGenres: realGenres,
                genreCounts: genreCounts,
                allGenresTitleCount: allGenresTitleCount,
                selectedGenreSlug: selectedGenreSlug,
                onLoadCounts: onLoadGenreCounts,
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
            LunaSortPickerSheetView(
                subtitle: categoryTitle,
                options: CatalogSortOption.allOptions.map {
                    LunaSortOptionItem(id: $0.id, label: $0.label, subtitle: $0.subtitle)
                },
                selectedID: selectedSort,
                maxHeight: 680,
                onSelect: { nextSort in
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
