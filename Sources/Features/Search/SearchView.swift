import SwiftUI

struct SearchView: View {
    private enum SearchControlFocus: Hashable {
        case kindFilter(TvSearchKindFilter)
        case recent(String)
        case retry
        case emptyReset
    }

    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lunaSubpageVisibility) private var subpageVisibility
    @Environment(\.lunaScrollToTopNonce) private var scrollToTopNonce
    @Environment(\.lunaContentEntryFocusNonce) private var contentEntryFocusNonce

    let initialQuery: String
    let isRootTab: Bool
    let isActiveTab: Bool
    let previewFocusFirstResult: Bool
    let previewFocusSearchField: Bool

    @State private var viewModel: SearchViewModel
    @State private var scrollPosition = ScrollPosition(idType: String.self)
    @State private var subpageToken = UUID()
    @State private var selectedCard: TvMediaCard?
    @State private var keyboardEntryFocusNonce: Int = 0
    @State private var lastFocusedKey: SearchInlineKey
    @State private var isKeyboardFocused: Bool = false

    @State private var mountedTracker = MountedEntryCardTracker()
    @State private var entryCardID: String?
    @State private var cardFocusNonce: Int = 0
    @State private var entryCardResetTask: Task<Void, Never>?
    @State private var previewFocusRetryTask: Task<Void, Never>?
    @State private var didApplyPreviewResultFocus: Bool = false

    @FocusState private var controlFocus: SearchControlFocus?
    @Namespace private var searchKindFocusNamespace

    private let columns = LunaTheme.posterGridColumns

    init(
        viewModel: SearchViewModel? = nil,
        initialQuery: String = "",
        isRootTab: Bool = false,
        isActiveTab: Bool = true,
        previewFocusFirstResult: Bool = false,
        previewFocusSearchField: Bool = false
    ) {
        self.initialQuery = initialQuery
        self.isRootTab = isRootTab
        self.isActiveTab = isActiveTab
        self.previewFocusFirstResult = previewFocusFirstResult
        self.previewFocusSearchField = previewFocusSearchField
        let resolvedVM = viewModel ?? SearchViewModel(
            initialQuery: initialQuery,
            isRootTab: isRootTab
        )
        _viewModel = State(initialValue: resolvedVM)
        let seedQuery = initialQuery.isEmpty ? resolvedVM.initialQuery : initialQuery
        _lastFocusedKey = State(initialValue: seedQuery == "Dune" ? .char("e") : .char("a"))
    }

    var body: some View {
        @Bindable var viewModel = viewModel
        let client = sessionStore.makeClient()
        let trimmedQuery = viewModel.trimmedQuery
        let results = viewModel.results

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: LunaTokens.Layout.blockGap) {
                if !isRootTab {
                    Text("Søk")
                        .font(LunaTheme.Font.pageTitle)
                        .foregroundStyle(LunaTheme.linen)
                        .padding(.horizontal, LunaTheme.horizontalGutter)
                }

                VStack(alignment: .leading, spacing: 14) {
                    SearchQueryReadoutBar(
                        query: viewModel.query,
                        trimmedQuery: trimmedQuery,
                        isKeyboardFocused: isKeyboardFocused,
                        isSearching: viewModel.isSearching,
                        resultsCount: results.count,
                        resultsSummaryText: viewModel.resultsSummaryText
                    )

                    SearchInlineKeyboardStripView(
                        query: $viewModel.query,
                        keyboardMode: viewModel.keyboardMode,
                        lastFocusedKey: $lastFocusedKey,
                        entryFocusNonce: keyboardEntryFocusNonce,
                        isEntryActive: !isRootTab || isActiveTab,
                        onApplyKey: { key in
                            viewModel.applyInlineKey(key)
                        },
                        onFocusPresenceChanged: { focused in
                            isKeyboardFocused = focused
                            if focused {
                                clearPendingCardFocusHandoff()
                            }
                        },
                        onScrollToTop: {
                            scrollPosition.scrollTo(edge: .top)
                        },
                        onMoveUp: {
                            guard isRootTab else { return }
                            scrollPosition.scrollTo(edge: .top)
                            subpageVisibility.revealTopBar()
                        },
                        onMoveDown: {
                            controlFocus = .kindFilter(viewModel.selectedKind)
                        }
                    )
                }
                .padding(.horizontal, LunaTheme.horizontalGutter)

                HStack(spacing: 10) {
                    ForEach(TvSearchKindFilter.allCases) { kind in
                        let isSelected = viewModel.selectedKind == kind
                        LunaPillButton(
                            kind.label,
                            isSelected: isSelected,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            guard viewModel.selectedKind != kind else { return }
                            viewModel.selectedKind = kind
                        }
                        .focused($controlFocus, equals: .kindFilter(kind))
                        .prefersDefaultFocus(isSelected, in: searchKindFocusNamespace)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: LunaTokens.Layout.compactControlH)
                .padding(.horizontal, LunaTheme.horizontalGutter)
                .focusScope(searchKindFocusNamespace)
                .focusSection()
                .onMoveCommand { direction in
                    if direction == .down {
                        focusFirstResultOrHistory(trimmedQuery: trimmedQuery)
                    } else if direction == .up {
                        keyboardEntryFocusNonce &+= 1
                    }
                }

                if trimmedQuery.count < 2 {
                    if !viewModel.recentSearches.isEmpty {
                        VStack(alignment: .leading, spacing: LunaTokens.Layout.headerGap) {
                            LunaSectionHeader(title: "Tidligere søk") {
                                LunaPillButton(LunaCopy.inlineKeyClear, prominence: .subtleChip, size: .compact) {
                                    viewModel.clearRecentSearches(session: sessionStore)
                                }
                            }
                            .padding(.horizontal, LunaTheme.horizontalGutter)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    ForEach(viewModel.recentSearches, id: \.self) { term in
                                        LunaPillButton(term, prominence: .glassPill, size: .compact) {
                                            viewModel.query = term
                                        }
                                        .focused($controlFocus, equals: .recent(term))
                                    }
                                }
                                .padding(.horizontal, LunaTheme.horizontalGutter)
                                .padding(.vertical, 6)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentMargins(.zero, for: .scrollContent)
                            .scrollClipDisabled()
                            .ignoresSafeArea(.container, edges: .horizontal)
                            .focusSection()
                        }
                    }
                } else {
                    if viewModel.isSearching && results.isEmpty {
                        LunaLoadingRow(message: "Søker…")
                            .padding(.horizontal, LunaTheme.horizontalGutter)
                    } else if let errorMessage = viewModel.errorMessage, results.isEmpty {
                        LunaInlineError(message: errorMessage) {
                            viewModel.triggerRetry()
                        }
                        .focused($controlFocus, equals: .retry)
                        .padding(.horizontal, LunaTheme.horizontalGutter)
                        .padding(.top, 12)
                    } else if !viewModel.isSearching && results.isEmpty {
                        LunaEmptyState(
                            headline: "Fant ikke «\(trimmedQuery)»",
                            actionTitle: LunaCopy.searchClearActionTitle,
                            actionSymbol: "xmark.circle",
                            actionProminence: .glassPill
                        ) {
                            clearSearchKeepingFieldFocus()
                        }
                        .focused($controlFocus, equals: .emptyReset)
                        .padding(.horizontal, LunaTheme.horizontalGutter)
                        .padding(.top, 48)
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: LunaTokens.Layout.gridRowGap) {
                            ForEach(results) { card in
                                PosterCardView(
                                    card: card,
                                    client: client,
                                    width: LunaTokens.Layout.gridPosterW,
                                    showStorageBadge: true,
                                    showRestingTitle: true,
                                    focusRequestNonce: card.id == entryCardID ? cardFocusNonce : 0,
                                    onSelect: {
                                        selectedCard = card
                                    },
                                    onPlayShortcut: {
                                        MediaCardMutator.launchPlayback(for: card, sessionStore: sessionStore)
                                    }
                                )
                                .id(card.id)
                                .lunaTrackMountedCard(id: card.id, in: mountedTracker)
                                .contextMenu {
                                    StandardPosterContextMenuItems(
                                        card: card,
                                        onPlay: {
                                            MediaCardMutator.launchPlayback(for: card, sessionStore: sessionStore)
                                        },
                                        onOpenDetails: {
                                            selectedCard = card
                                        },
                                        onToggleWatched: {
                                            Task { @MainActor in
                                                await viewModel.toggleWatched(card, session: sessionStore)
                                                return
                                            }
                                        },
                                        onToggleWatchlist: {
                                            Task { @MainActor in
                                                await viewModel.toggleWatchlist(card, session: sessionStore)
                                                return
                                            }
                                        }
                                    )
                                }
                            }
                        }
                        .scrollTargetLayout()
                        .padding(.top, 8)
                        .padding(.horizontal, LunaTheme.horizontalGutter)
                        .padding(.bottom, 72)
                        .focusSection()
                    }
                }
            }
            .padding(.top, isRootTab ? LunaTokens.Layout.contentTop : LunaTokens.Layout.subpageTop)
            .padding(.bottom, 72)
        }
        .scrollPosition($scrollPosition)
        .contentMargins(.zero, for: .scrollContent)
        .scrollClipDisabled()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .ignoresSafeArea()
        .lunaRootScrollTopBarTracking(tab: .search, isEnabled: isRootTab)
        .onChange(of: controlFocus) { _, newFocus in
            if newFocus != nil {
                clearPendingCardFocusHandoff()
            }
        }
        .onChange(of: scrollToTopNonce) { _, _ in
            guard isRootTab, isActiveTab else { return }
            withAnimation(LunaFocusStyle.calmEaseOut(duration: 0.22, reduceMotion: reduceMotion)) {
                scrollPosition.scrollTo(edge: .top)
            }
        }
        .onChange(of: contentEntryFocusNonce) { _, _ in
            guard isRootTab, isActiveTab else { return }
            clearPendingCardFocusHandoff()
            scrollPosition.scrollTo(edge: .top)
            keyboardEntryFocusNonce &+= 1
        }
        .lunaBottomToast(message: $viewModel.mutationErrorBanner, tone: .danger)
        .focusSection()
        .lunaNavigationContainerBackdrop(
            isEnabled: !isRootTab,
            mode: .ambient(isPaused: !isRootTab && sessionStore.activePlaybackTarget != nil)
        )
        .toolbar(.hidden, for: .tabBar)
        .navigationDestination(item: $selectedCard) { card in
            MediaDetailView(mediaType: card.mediaType, itemId: card.itemId, initialTitle: card.title)
        }
        .onAppear {
            viewModel.loadRecentSearches(session: sessionStore)
            if !isRootTab {
                subpageVisibility.enterSubpage(subpageToken)
            }
            if previewFocusSearchField {
                keyboardEntryFocusNonce &+= 1
                previewFocusRetryTask?.cancel()
                previewFocusRetryTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 140_000_000)
                    guard !Task.isCancelled else { return }
                    if !isKeyboardFocused && controlFocus == nil {
                        keyboardEntryFocusNonce &+= 1
                    }
                    previewFocusRetryTask = nil
                    return
                }
            }
        }
        .task(id: "\(trimmedQuery)#\(viewModel.selectedKind.rawValue)#\(viewModel.searchRetryNonce)#\(sessionStore.homeRefreshNonce)#active:\(isActiveTab)") {
            await viewModel.handleSearchTrigger(session: sessionStore, isActiveTab: isActiveTab)
            if previewFocusFirstResult, !didApplyPreviewResultFocus, let firstID = viewModel.results.first?.id {
                didApplyPreviewResultFocus = true
                handoffFocusToCard(firstID)
            }
        }
        .onDisappear {
            previewFocusRetryTask?.cancel()
            previewFocusRetryTask = nil
            clearPendingCardFocusHandoff()
            viewModel.cancelAllTasks()
            if SubpageVisibilityPolicy.shouldLeaveSubpageOnDisappear(
                isRootTab: isRootTab,
                hasPushedChildDestination: selectedCard != nil,
                hasActivePlayback: sessionStore.activePlaybackTarget != nil
            ) {
                subpageVisibility.leaveSubpage(subpageToken)
            }
        }
    }

    private func focusFirstResultOrHistory(trimmedQuery: String) {
        if trimmedQuery.count < 2 {
            if let firstRecent = viewModel.recentSearches.first {
                controlFocus = .recent(firstRecent)
            }
        } else if !viewModel.results.isEmpty {
            if !mountedTracker.hasAnyMounted, let firstID = viewModel.results.first?.id {
                scrollPosition.scrollTo(id: firstID, anchor: .top)
            }
            if let resolvedID = mountedTracker.resolveEntryID(orderedIDs: viewModel.results.map(\.id)) {
                handoffFocusToCard(resolvedID)
            }
        } else if viewModel.errorMessage != nil {
            controlFocus = .retry
        } else if !viewModel.isSearching {
            controlFocus = .emptyReset
        }
    }

    private func handoffFocusToCard(_ targetID: String) {
        entryCardResetTask?.cancel()
        entryCardID = targetID
        cardFocusNonce &+= 1
        entryCardResetTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard !Task.isCancelled else { return }
            entryCardID = nil
            entryCardResetTask = nil
            return
        }
    }

    private func clearPendingCardFocusHandoff() {
        entryCardResetTask?.cancel()
        entryCardResetTask = nil
        entryCardID = nil
    }

    private func clearSearchKeepingFieldFocus() {
        clearPendingCardFocusHandoff()
        lastFocusedKey = .char("a")
        keyboardEntryFocusNonce &+= 1
        viewModel.clearQuery()
    }
}

private struct SearchQueryReadoutBar: View {
    let query: String
    let trimmedQuery: String
    let isKeyboardFocused: Bool
    let isSearching: Bool
    let resultsCount: Int
    let resultsSummaryText: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: LunaTokens.Radius.card, style: .continuous)
        let surface = isKeyboardFocused ? LunaTheme.surfaceSelected : LunaTheme.surfaceRaised
        let border = isKeyboardFocused
            ? LunaTheme.focusGoldBorder.opacity(LunaFocusStyle.borderOpacity)
            : LunaTheme.warmBorder

        HStack(spacing: 14) {
            Image(systemName: "magnifyingglass")
                .font(LunaTheme.Font.pillIcon)
                .foregroundStyle(isKeyboardFocused ? LunaTheme.amber : LunaTheme.muted)

            HStack(spacing: 2) {
                if query.isEmpty {
                    if isKeyboardFocused {
                        cursorView
                    }
                    Text(LunaCopy.searchPlaceholder)
                        .font(LunaTheme.Font.body)
                        .foregroundStyle(LunaTheme.muted)
                        .lineLimit(1)
                } else {
                    Text(query)
                        .font(LunaTheme.Font.body)
                        .foregroundStyle(LunaTheme.linen)
                        .lineLimit(1)
                        .truncationMode(.head)

                    if isKeyboardFocused {
                        cursorView
                    }
                }
            }

            Spacer(minLength: 16)

            if isSearching {
                ProgressView()
            }

            if trimmedQuery.count >= 2 && resultsCount > 0 {
                Text(resultsSummaryText)
                    .font(LunaTheme.Font.caption.monospacedDigit())
                    .foregroundStyle(LunaTheme.muted)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, minHeight: 52, maxHeight: 52, alignment: .leading)
        .background(shape.fill(surface))
        .overlay {
            shape.strokeBorder(
                border,
                lineWidth: isKeyboardFocused ? LunaFocusStyle.borderWidth : LunaTokens.Layout.hairlineWidth
            )
            .transaction { $0.animation = nil }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(LunaCopy.searchPlaceholder)
        .accessibilityValue(query)
    }

    private var cursorView: some View {
        Capsule()
            .fill(LunaTheme.amber)
            .frame(width: 2, height: 26)
    }
}

private struct SearchInlineKeyboardStripView: View {
    @Binding var query: String
    let keyboardMode: SearchInlineKeyboardMode
    @Binding var lastFocusedKey: SearchInlineKey
    let entryFocusNonce: Int
    let isEntryActive: Bool
    let onApplyKey: @MainActor (SearchInlineKey) -> Void
    let onFocusPresenceChanged: @MainActor (Bool) -> Void
    let onScrollToTop: @MainActor () -> Void
    let onMoveUp: @MainActor () -> Void
    let onMoveDown: @MainActor () -> Void

    @FocusState private var focusedKey: SearchInlineKey?
    @Namespace private var keyboardFocusNamespace

    private var resolvedDefaultKey: SearchInlineKey {
        if case let .char(ch) = lastFocusedKey,
           !keyboardMode.characterKeys.contains(ch) {
            return keyboardMode.characterKeys.first.map(SearchInlineKey.char) ?? .toggleMode
        }
        return lastFocusedKey
    }

    var body: some View {
        let keyWidth: CGFloat = (keyboardMode == .letters) ? 40 : 46

        HStack(spacing: 0) {
            HStack(spacing: 3) {
                ForEach(keyboardMode.characterKeys, id: \.self) { ch in
                    let key = SearchInlineKey.char(ch)
                    inlineKey(title: ch, key: key, width: keyWidth, accessibilityLabel: ch)
                }
            }

            Rectangle()
                .fill(LunaTheme.warmBorderStrong)
                .frame(width: 1, height: 22)
                .padding(.horizontal, 6)
                .allowsHitTesting(false)

            HStack(spacing: 6) {
                inlineKey(title: LunaCopy.inlineKeySpace, key: .space, width: 152, accessibilityLabel: LunaCopy.inlineKeySpaceAccessibility)
                inlineKey(systemImage: "delete.left", key: .backspace, width: 52, accessibilityLabel: LunaCopy.inlineKeyBackspaceAccessibility)
                inlineKey(title: LunaCopy.inlineKeyClear, key: .clear, width: 78, isDimmed: query.isEmpty, accessibilityLabel: LunaCopy.inlineKeyClearAccessibility)
                inlineKey(title: keyboardMode.toggleLabel, key: .toggleMode, width: 72, accessibilityLabel: keyboardMode.toggleAccessibilityLabel)

                LunaSystemKeyboardButton(
                    placeholder: LunaCopy.searchPlaceholder,
                    text: $query,
                    width: 52,
                    height: 46,
                    externalFocus: focusedKey == .systemKeyboard,
                    onEditingEnded: {
                        focusedKey = .systemKeyboard
                        lastFocusedKey = .systemKeyboard
                    }
                )
                .focused($focusedKey, equals: .systemKeyboard)
                .prefersDefaultFocus(resolvedDefaultKey == .systemKeyboard, in: keyboardFocusNamespace)
            }

            Spacer(minLength: 0)
        }
        .frame(height: 46)
        .focusScope(keyboardFocusNamespace)
        .focusSection()
        .lunaEntryFocusTarget(
            nonce: entryFocusNonce,
            isActive: isEntryActive,
            triggerOnInitialNonZeroNonce: false,
            focus: $focusedKey,
            target: { resolvedDefaultKey },
            onTrigger: onScrollToTop
        )
        .onChange(of: focusedKey) { _, newValue in
            if let newValue {
                lastFocusedKey = newValue
                onFocusPresenceChanged(true)
            } else {
                onFocusPresenceChanged(false)
            }
        }
        .onMoveCommand { direction in
            if direction == .up { onMoveUp() } else if direction == .down { onMoveDown() }
        }
    }

    private func inlineKey(
        title: String? = nil,
        systemImage: String? = nil,
        key: SearchInlineKey,
        width: CGFloat,
        isDimmed: Bool = false,
        accessibilityLabel: String
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: LunaTokens.Radius.chip, style: .continuous)
        return Button {
            onApplyKey(key)
        } label: {
            SearchInlineKeyButtonLabel(
                title: title,
                systemImage: systemImage,
                width: width,
                isFocused: focusedKey == key,
                isDimmed: isDimmed
            )
        }
        .lunaChromelessButton(shape)
        .focused($focusedKey, equals: key)
        .prefersDefaultFocus(resolvedDefaultKey == key, in: keyboardFocusNamespace)
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct SearchInlineKeyButtonLabel: View {
    @Environment(\.isFocused) private var envFocused

    let title: String?
    let systemImage: String?
    let width: CGFloat
    let isFocused: Bool
    let isDimmed: Bool

    var body: some View {
        let effectiveFocused = envFocused || isFocused
        let shape = RoundedRectangle(cornerRadius: LunaTokens.Radius.chip, style: .continuous)
        let foreground: Color = effectiveFocused
            ? LunaTokens.Text.onAccent
            : (isDimmed ? LunaTheme.muted.opacity(0.45) : LunaTheme.moonlight)

        Group {
            if let title {
                Text(title).font(LunaTheme.Font.compactPillLabel).lineLimit(1)
            } else if let systemImage {
                Image(systemName: systemImage).font(LunaTheme.Font.pillIcon)
            }
        }
        .foregroundStyle(foreground)
        .transaction { $0.animation = nil }
        .frame(width: width, height: 46)
        .background {
            Group {
                if effectiveFocused {
                    shape.fill(LunaTheme.playFocusGradient)
                } else {
                    shape.fill(isDimmed ? LunaTheme.surfaceRaised.opacity(0.72) : LunaTheme.surfaceRaised)
                }
            }
            .transaction { $0.animation = nil }
        }
        .overlay {
            Group {
                if !effectiveFocused {
                    shape.strokeBorder(isDimmed ? LunaTheme.warmBorderSubtle : LunaTheme.warmBorder, lineWidth: LunaTokens.Layout.hairlineWidth)
                }
            }
            .transaction { $0.animation = nil }
        }
        .lunaFocusSurface(.control, isFocused: effectiveFocused, cornerRadius: LunaTokens.Radius.chip)
    }
}
