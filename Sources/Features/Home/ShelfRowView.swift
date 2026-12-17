import SwiftUI

struct ShelfRowView: View {
    static let homeBackdropWidth: CGFloat = 432
    static let homeBackdropHeight: CGFloat = 243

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
        let seeAllHeight = isBackdrop ? Self.homeBackdropHeight : LunaTokens.Layout.posterH
        let seeAllRadius = isBackdrop ? LunaTheme.cardRadius : LunaTheme.posterRadius
        let removeTitle = rowRemoveActionTitle
        let headerMetaText = Self.resolvedHeaderMetaText(
            isContinue: isContinue,
            firstCard: row.items.first,
            tonightReasonLabel: tonightReasonLabel
        )

        VStack(alignment: .leading, spacing: 12) {
            LunaSectionHeader(
                title: row.title,
                metaText: headerMetaText
            )
            .padding(.horizontal, LunaTheme.horizontalGutter)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: LunaTokens.Layout.cardGap) {
                    ForEach(Array(row.items.enumerated()), id: \.element.id) { idx, card in
                        let cardKey = DetailReturnFocusPolicy.homeCardTransitionID(rowId: row.rowId, itemId: card.itemId)
                        let directNonce = cardKey == entryCardKey ? entryFocusNonce : 0

                        Group {
                            if isContinue {
                                BackdropCardView(
                                    card: card,
                                    client: client,
                                    variant: .continueWatching,
                                    width: Self.homeBackdropWidth,
                                    focusRequestNonce: directNonce,
                                    zoomTransitionID: cardKey,
                                    zoomTransitionNamespace: zoomTransitionNamespace,
                                    onFocusChanged: { focused in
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
                                    width: Self.homeBackdropWidth,
                                    focusRequestNonce: directNonce,
                                    zoomTransitionID: cardKey,
                                    zoomTransitionNamespace: zoomTransitionNamespace,
                                    onFocusChanged: { focused in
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
                                    width: Self.homeBackdropWidth,
                                    showStorageBadge: true,
                                    focusRequestNonce: directNonce,
                                    zoomTransitionID: cardKey,
                                    zoomTransitionNamespace: zoomTransitionNamespace,
                                    onFocusChanged: { focused in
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
                                    width: LunaTokens.Layout.posterW,
                                    showStorageBadge: true,
                                    showRestingTitle: false,
                                    focusRequestNonce: directNonce,
                                    zoomTransitionID: cardKey,
                                    zoomTransitionNamespace: zoomTransitionNamespace,
                                    onFocusChanged: { focused in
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
                        .prefersDefaultFocus(isDefaultFocusRow && idx == 0, in: focusNamespace)
                        .onAppear {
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

                    if row.hasMore == true {
                        SeeAllShelfCardButton(
                            width: LunaTokens.Layout.posterW,
                            height: seeAllHeight,
                            cornerRadius: seeAllRadius
                        ) {
                            onSeeAllRow(row)
                        }
                    }
                }
                .padding(.horizontal, LunaTheme.horizontalGutter)
                .padding(.vertical, 6)
            }
            .contentMargins(.zero, for: .scrollContent)
            .scrollClipDisabled()
            .lunaTrailingEdgeFade(width: 96, verticalBleed: 64, leadingBleed: 48)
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
}

private struct SeeAllShelfCardButton: View {
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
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
                    .fill(isFocused ? LunaTheme.surfaceElevated : LunaTheme.surface)
            )
            .lunaFocusSurface(.card, isFocused: isFocused, cornerRadius: cornerRadius)
        }
        .lunaChromelessButton(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .focused($isFocused)
    }
}
