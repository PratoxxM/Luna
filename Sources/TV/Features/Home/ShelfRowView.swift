import SwiftUI

struct ShelfRowView: View {
    static let continueBackdropWidth: CGFloat = 564
    static let continueBackdropHeight: CGFloat = 317
    static let continueCardSpacing: CGFloat = 34
    static let compactBackdropWidth: CGFloat = 416
    static let compactBackdropHeight: CGFloat = 234
    static let compactBackdropSpacing: CGFloat = 32
    nonisolated static let compactThreeColumnBackdropWidth: CGFloat = 564
    nonisolated static let compactThreeColumnBackdropHeight: CGFloat = 252
    nonisolated static let compactThreeColumnBackdropSpacing: CGFloat = 34
    nonisolated static let posterCardWidth: CGFloat = LunaTokens.Layout.gridPosterW
    nonisolated static let posterCardHeight: CGFloat = LunaTokens.Layout.gridPosterH
    nonisolated static let posterCardSpacing: CGFloat = LunaTokens.Layout.cardGap
    nonisolated static let headerToShelfSpacing: CGFloat = 17
    nonisolated static let shelfVerticalPadding: CGFloat = 3
    nonisolated static let backdropTrailingFadeWidth: CGFloat = 14
    nonisolated static let backdropTrailingClearTailWidth: CGFloat = 50
    nonisolated static let posterTrailingFadeWidth: CGFloat = 14
    nonisolated static let posterTrailingClearTailWidth: CGFloat = 50

    nonisolated static func resolvedCompactBackdropMetrics(itemCount: Int) -> (width: CGFloat, height: CGFloat, spacing: CGFloat) {
        if itemCount == 3 {
            return (
                width: compactThreeColumnBackdropWidth,
                height: compactThreeColumnBackdropHeight,
                spacing: compactThreeColumnBackdropSpacing
            )
        }
        return (
            width: compactBackdropWidth,
            height: compactBackdropHeight,
            spacing: compactBackdropSpacing
        )
    }

    nonisolated static func isNewEpisodesRow(_ row: TvShelfRow) -> Bool {
        let lowerId = row.rowId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerSource = (row.sourceKind ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerTitle = row.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lowerId == "new-episodes"
            || lowerSource == "active_series"
            || lowerSource == "system_active_series"
            || lowerTitle == "nye episoder"
    }

    let row: TvShelfRow
    var tonightReasonLabel: String? = nil
    let isDefaultFocusRow: Bool
    let mountedTracker: MountedEntryCardTracker
    let entryCardKey: String?
    let entryFocusNonce: Int
    let focusNamespace: Namespace.ID
    let client: LunaCoreClient?
    var onFocusArtworkURL: ((URL?) -> Void)? = nil
    var zoomTransitionNamespace: Namespace.ID? = nil
    var onCardFocusedKey: ((String) -> Void)? = nil

    let onSelectCard: (TvMediaCard) -> Void
    let onPlayContinueCard: (TvMediaCard) -> Void
    let onPickSourceForCard: (TvMediaCard) -> Void
    let onToggleWatchlist: (TvMediaCard) -> Void
    let onMarkWatched: (TvMediaCard) -> Void
    let onRemoveFromOngoing: (TvMediaCard) -> Void
    let onRemoveFromList: (TvMediaCard, TvShelfRow) -> Void
    let onSeeAllRow: (TvShelfRow) -> Void

    @State private var rowFocus = LunaRowFocusTracker()

    private var isOngoingRow: Bool {
        CustomRowContextPolicy.isOngoingList(
            explicitFlag: false,
            rowId: row.rowId,
            sourceKind: row.sourceKind
        )
    }

    private var rowRemoveActionTitle: String? {
        CustomRowContextPolicy.removeActionTitle(
            explicitFlag: isOngoingRow,
            rowId: row.rowId,
            sourceKind: row.sourceKind
        )
    }

    private func triggerRemoveAction(for card: TvMediaCard) {
        if isOngoingRow {
            onRemoveFromOngoing(card)
        } else if rowRemoveActionTitle != nil {
            onRemoveFromList(card, row)
        }
    }

    nonisolated static func resolvedHeaderMetaText(
        isContinue: Bool,
        firstCard: TvMediaCard?,
        tonightReasonLabel: String?
    ) -> String? {
        guard isContinue,
              let reason = tonightReasonLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
              !reason.isEmpty else {
            return nil
        }
        if let firstCard {
            if firstCard.origin == "phone" || firstCard.origin == "tonight" {
                return nil
            }
            if let originLabel = firstCard.originLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
               !originLabel.isEmpty,
               originLabel.caseInsensitiveCompare(reason) == .orderedSame {
                return nil
            }
        }
        return reason
    }

    var body: some View {
        let isContinue = row.rowStyle == "continue_backdrop" || row.sourceKind == "system_continue"
        let isUpcoming = !isContinue && (
            row.rowStyle == "upcoming_backdrop"
            || row.sourceKind == "system_upcoming"
            || row.sourceKind == "upcoming"
        )
        let isBackdrop = isContinue || isUpcoming || row.rowStyle == "backdrop"
        let isNewEpisodes = Self.isNewEpisodesRow(row)
        let compactMetrics = Self.resolvedCompactBackdropMetrics(itemCount: row.items.count)
        let backdropWidth = isContinue ? Self.continueBackdropWidth : compactMetrics.width
        let backdropHeight = isContinue ? Self.continueBackdropHeight : compactMetrics.height
        let seeAllHeight = isContinue
            ? Self.continueBackdropHeight
            : (isBackdrop ? backdropHeight : Self.posterCardHeight)
        let seeAllRadius = isBackdrop ? LunaTheme.cardRadius : LunaTheme.posterRadius
        let removeTitle = rowRemoveActionTitle
        let headerMetaText = Self.resolvedHeaderMetaText(
            isContinue: isContinue,
            firstCard: row.items.first,
            tonightReasonLabel: tonightReasonLabel
        )

        let rowSpacing: CGFloat = isContinue
            ? Self.continueCardSpacing
            : (isBackdrop ? compactMetrics.spacing : Self.posterCardSpacing)

        VStack(alignment: .leading, spacing: Self.headerToShelfSpacing) {
            LunaSectionHeader(
                title: row.title,
                metaText: headerMetaText,
                usesSerif: true
            )
            .padding(.horizontal, LunaTheme.horizontalGutter)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: rowSpacing) {
                    let firstItemID = row.items.first?.id
                    ForEach(row.items) { card in
                        let cardKey = DetailReturnFocusPolicy.homeCardTransitionID(rowId: row.rowId, itemId: card.itemId)
                        let directNonce = cardKey == entryCardKey ? entryFocusNonce : 0
                        // Cards ignore dimming while focused, so row-level presence is enough.
                        let isSiblingDimmed = rowFocus.hasFocus

                        Group {
                            if isContinue {
                                BackdropCardView(
                                    card: card,
                                    client: client,
                                    variant: .continueWatching,
                                    width: backdropWidth,
                                    isSiblingDimmed: isSiblingDimmed,
                                    focusRequestNonce: directNonce,
                                    zoomTransitionID: cardKey,
                                    zoomTransitionNamespace: zoomTransitionNamespace,
                                    onFocusChanged: { focused in
                                        updateRowFocus(key: cardKey, isFocused: focused)
                                        if focused {
                                            onCardFocusedKey?(cardKey)
                                            onFocusArtworkURL?(
                                                client?.resolveArtworkURL(card.preferredLandscapePath, target: .landscape2x)
                                            )
                                        }
                                    },
                                    onPrimaryAction: { onPlayContinueCard(card) }
                                )
                                .contextMenu {
                                    continueContextMenu(for: card)
                                }
                            } else if isUpcoming {
                                BackdropCardView(
                                    card: card,
                                    client: client,
                                    variant: .upcomingEpisode,
                                    width: backdropWidth,
                                    height: backdropHeight,
                                    isSiblingDimmed: isSiblingDimmed,
                                    focusRequestNonce: directNonce,
                                    zoomTransitionID: cardKey,
                                    zoomTransitionNamespace: zoomTransitionNamespace,
                                    onFocusChanged: { focused in
                                        updateRowFocus(key: cardKey, isFocused: focused)
                                        if focused {
                                            onCardFocusedKey?(cardKey)
                                            onFocusArtworkURL?(
                                                client?.resolveArtworkURL(card.preferredLandscapePath, target: .landscape2x)
                                            )
                                        }
                                    },
                                    onPrimaryAction: { onSelectCard(card) }
                                )
                                .contextMenu {
                                    upcomingContextMenu(for: card)
                                }
                            } else if isBackdrop {
                                BackdropCardView(
                                    card: card,
                                    client: client,
                                    variant: .standard,
                                    width: backdropWidth,
                                    height: backdropHeight,
                                    isSiblingDimmed: isSiblingDimmed,
                                    focusRequestNonce: directNonce,
                                    zoomTransitionID: cardKey,
                                    zoomTransitionNamespace: zoomTransitionNamespace,
                                    onFocusChanged: { focused in
                                        updateRowFocus(key: cardKey, isFocused: focused)
                                        if focused {
                                            onCardFocusedKey?(cardKey)
                                            onFocusArtworkURL?(
                                                client?.resolveArtworkURL(card.preferredLandscapePath, target: .landscape2x)
                                            )
                                        }
                                    },
                                    onPrimaryAction: { onSelectCard(card) },
                                    onPlayShortcut: { onPlayContinueCard(card) }
                                )
                                .contextMenu {
                                    standardContextMenu(for: card, removeTitle: removeTitle)
                                }
                            } else {
                                PosterCardView(
                                    card: card,
                                    client: client,
                                    width: Self.posterCardWidth,
                                    showRestingTitle: true,
                                    preferEpisodeMeta: true,
                                    hideNewEpisodeCornerBadge: isNewEpisodes,
                                    suppressNewLabelInMeta: isNewEpisodes,
                                    isSiblingDimmed: isSiblingDimmed,
                                    focusRequestNonce: directNonce,
                                    zoomTransitionID: cardKey,
                                    zoomTransitionNamespace: zoomTransitionNamespace,
                                    onFocusChanged: { focused in
                                        updateRowFocus(key: cardKey, isFocused: focused)
                                        if focused {
                                            onCardFocusedKey?(cardKey)
                                            onFocusArtworkURL?(
                                                client?.resolveArtworkURL(card.preferredPosterPath, target: .poster2x)
                                            )
                                        }
                                    },
                                    onSelect: { onSelectCard(card) },
                                    onPlayShortcut: { onPlayContinueCard(card) }
                                )
                                .contextMenu {
                                    standardContextMenu(for: card, removeTitle: removeTitle)
                                }
                            }
                        }
                        .lunaTrackMountedCard(id: cardKey, in: mountedTracker)
                        .prefersDefaultFocus(isDefaultFocusRow && card.id == firstItemID, in: focusNamespace)
                        .onAppear {
                            if let idx = row.items.firstIndex(where: { $0.id == card.id }) {
                                ArtworkPipeline.shared.prefetchUpcomingCards(
                                    in: row.items,
                                    afterIndex: idx,
                                    isBackdrop: isBackdrop,
                                    maxLookahead: 10,
                                    scope: "home:\(row.id)",
                                    client: client
                                )
                            }
                        }
                    }

                    if row.hasMore == true {
                        let seeAllKey = "\(row.rowId)#see-all"
                        SeeAllShelfCardButton(
                            width: Self.posterCardWidth,
                            height: seeAllHeight,
                            cornerRadius: seeAllRadius,
                            isSiblingDimmed: rowFocus.hasFocus,
                            focusRequestNonce: seeAllKey == entryCardKey ? entryFocusNonce : 0,
                            onFocusChanged: { focused in
                                updateRowFocus(key: seeAllKey, isFocused: focused)
                            }
                        ) {
                            onSeeAllRow(row)
                        }
                    }
                }
                .padding(.horizontal, LunaTheme.horizontalGutter)
                .padding(.vertical, Self.shelfVerticalPadding)
            }
            .contentMargins(.zero, for: .scrollContent)
            .scrollClipDisabled()
            .lunaTrailingEdgeFade(
                width: isBackdrop ? Self.backdropTrailingFadeWidth : Self.posterTrailingFadeWidth,
                clearTailWidth: isBackdrop ? Self.backdropTrailingClearTailWidth : Self.posterTrailingClearTailWidth,
                verticalBleed: 64,
                leadingBleed: 48
            )
            .focusSection()
            .onDisappear {
                ArtworkPipeline.shared.cancelPrefetch(scope: "home:\(row.id)")
            }
        }
    }

    @ViewBuilder
    private func continueContextMenu(for card: TvMediaCard) -> some View {
        Button {
            onPlayContinueCard(card)
        } label: {
            Label("Spill av", systemImage: "play.fill")
        }

        Button {
            onSelectCard(card)
        } label: {
            Label("Åpne detaljer", systemImage: "info.circle")
        }

        Button {
            onPickSourceForCard(card)
        } label: {
            Label("Velg utgave…", systemImage: "arrow.triangle.2.circlepath")
        }

        let isWatched = card.progress?.watched == true
        Button {
            onMarkWatched(card)
        } label: {
            Label(
                isWatched ? "Marker som usett" : "Marker som sett",
                systemImage: isWatched ? "checkmark.circle.fill" : "checkmark.circle"
            )
        }

        Button {
            onRemoveFromOngoing(card)
        } label: {
            Label("Fjern fra pågående", systemImage: "minus.circle")
        }
    }

    @ViewBuilder
    private func upcomingContextMenu(for card: TvMediaCard) -> some View {
        Button {
            onSelectCard(card)
        } label: {
            Label("Åpne detaljer", systemImage: "info.circle")
        }

        Button {
            onRemoveFromOngoing(card)
        } label: {
            Label("Fjern fra pågående", systemImage: "minus.circle")
        }
    }

    @ViewBuilder
    private func standardContextMenu(for card: TvMediaCard, removeTitle: String?) -> some View {
        StandardPosterContextMenuItems(
            card: card,
            onPlay: { onPlayContinueCard(card) },
            onOpenDetails: { onSelectCard(card) },
            onToggleWatched: { onMarkWatched(card) },
            onToggleWatchlist: { onToggleWatchlist(card) },
            removeActionTitle: removeTitle,
            onRemoveFromContainer: removeTitle == nil ? nil : {
                triggerRemoveAction(for: card)
            }
        )
    }

    private func updateRowFocus(key: String, isFocused: Bool) {
        rowFocus.update(key: key, isFocused: isFocused)
    }
}

private struct SeeAllShelfCardButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    var isSiblingDimmed: Bool = false
    var focusRequestNonce: Int = 0
    var onFocusChanged: ((Bool) -> Void)? = nil
    let action: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        Button(action: action) {
            VStack(spacing: 14) {
                Image(systemName: "arrow.right")
                    .font(LunaTheme.Font.sectionTitle)
                    .foregroundStyle(isFocused ? LunaTheme.linen : LunaTheme.moonlight)

                Text("Se alle")
                    .font(LunaTheme.Font.cardTitle)
                    .foregroundStyle(LunaTheme.linen)
            }
            .frame(width: width, height: height)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(isFocused ? LunaTheme.surfaceCard : LunaTheme.surfacePanel)
            )
            .lunaFocusSurface(.card, isFocused: isFocused, cornerRadius: cornerRadius)
        }
        .lunaChromelessButton(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .focused($isFocused)
        .lunaRequestDirectFocus(nonce: focusRequestNonce, isFocused: $isFocused)
        .onChange(of: isFocused) { _, focused in
            onFocusChanged?(focused)
        }
        .opacity((isSiblingDimmed && !isFocused) ? 0.90 : 1.0)
        .animation(LunaFocusStyle.calmEaseOut(duration: 0.18, reduceMotion: reduceMotion), value: isSiblingDimmed && !isFocused)
    }
}
