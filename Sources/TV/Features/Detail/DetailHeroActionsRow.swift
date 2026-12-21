import SwiftUI

/// Isolated action row for `DetailHeroHeaderView` owning `@FocusState focusedHeroAction`
/// so Left/Right movement across hero buttons never re-renders the hero artwork, logo, or metadata.
struct DetailHeroActionsRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let item: TvItemDetail
    let primaryPlayTitle: String
    let primaryPlayProgressFraction: Double?
    let availableSourceCount: Int?
    let focusNamespace: Namespace.ID
    let prefersDefaultPlayFocus: Bool
    var focusPlayNonce: Int = 0
    let onClearOverviewFocus: @MainActor () -> Void
    let onHeroInteracted: (() -> Void)?
    let onPlay: () -> Void
    let onRestartFromBeginning: (() -> Void)?
    let onToggleWatchlist: () -> Void
    let onToggleWatched: () -> Void
    let onPickSource: () -> Void
    let onOpenMore: () -> Void

    @FocusState private var focusedHeroAction: DetailHeroHeaderView.HeroActionFocus?
    @State private var didApplyInitialPlayFocus: Bool = false
    @Namespace private var heroActionsNamespace

    private var watchedButtonAccessibilityLabel: String {
        if item.watched {
            return "Marker som usett"
        }
        if item.mediaType == "series", let next = item.nextUp {
            let code = LunaCopy.formatCompactEpisodeCode(
                season: next.season,
                episode: next.episode
            ) ?? "S\(next.season)E\(next.episode)"
            return "Marker \(code) som sett"
        }
        return "Marker som sett"
    }

    var body: some View {
        let canRestart = primaryPlayProgressFraction != nil && onRestartFromBeginning != nil
        let helperText = DetailHeroHeaderView.iconHelperText(for: focusedHeroAction, item: item)

        HStack(alignment: .top, spacing: 12) {
            LunaPillButton(
                primaryPlayTitle,
                systemImage: "play.fill",
                prominence: .primary,
                size: .regular,
                progressFraction: primaryPlayProgressFraction
            ) {
                onHeroInteracted?()
                onPlay()
            }
            .focusEffectDisabled(true)
            .focused($focusedHeroAction, equals: .play)
            .prefersDefaultFocus(true, in: heroActionsNamespace)
            .prefersDefaultFocus(prefersDefaultPlayFocus, in: focusNamespace)

            LunaPillButton(
                DetailHeroHeaderView.editionButtonTitle(sourceCount: availableSourceCount),
                systemImage: "film.stack",
                prominence: .glassPill
            ) {
                onHeroInteracted?()
                onPickSource()
            }
            .focusEffectDisabled(true)
            .focused($focusedHeroAction, equals: .edition)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    if canRestart, let onRestartFromBeginning {
                        LunaIconButton(
                            systemImage: "arrow.counterclockwise",
                            isSelected: false,
                            externalIsFocused: focusedHeroAction == .restart,
                            diameter: DetailHeroHeaderView.heroActionHeight,
                            accessibilityLabel: "Start fra begynnelsen"
                        ) {
                            onHeroInteracted?()
                            onRestartFromBeginning()
                        }
                        .focusEffectDisabled(true)
                        .focused($focusedHeroAction, equals: .restart)
                    }

                    LunaIconButton(
                        systemImage: DetailHeroHeaderView.watchlistIconName(inWatchlist: item.inWatchlist),
                        isSelected: item.inWatchlist,
                        selectedIconColor: DetailHeroHeaderView.watchlistSavedIconColor,
                        externalIsFocused: focusedHeroAction == .watchlist,
                        diameter: DetailHeroHeaderView.heroActionHeight,
                        accessibilityLabel: item.inWatchlist ? "I huskeliste" : "Legg i huskeliste"
                    ) {
                        onHeroInteracted?()
                        onToggleWatchlist()
                    }
                    .focusEffectDisabled(true)
                    .focused($focusedHeroAction, equals: .watchlist)

                    LunaIconButton(
                        systemImage: DetailHeroHeaderView.watchedIconName(watched: item.watched),
                        isSelected: item.watched,
                        externalIsFocused: focusedHeroAction == .watched,
                        diameter: DetailHeroHeaderView.heroActionHeight,
                        accessibilityLabel: watchedButtonAccessibilityLabel
                    ) {
                        onHeroInteracted?()
                        onToggleWatched()
                    }
                    .focusEffectDisabled(true)
                    .focused($focusedHeroAction, equals: .watched)

                    LunaIconButton(
                        systemImage: "ellipsis",
                        isSelected: false,
                        externalIsFocused: focusedHeroAction == .more,
                        diameter: DetailHeroHeaderView.heroActionHeight,
                        accessibilityLabel: "Flere valg"
                    ) {
                        onHeroInteracted?()
                        onOpenMore()
                    }
                    .focusEffectDisabled(true)
                    .focused($focusedHeroAction, equals: .more)
                }

                Color.clear
                    .frame(minWidth: 240, maxWidth: 260, minHeight: 28, maxHeight: 28)
                    .overlay(alignment: .leading) {
                        Text(helperText ?? " ")
                            .font(LunaTheme.Font.iconHelperLabel)
                            .foregroundStyle(LunaTheme.sandMuted)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .opacity(helperText == nil ? 0.0 : 1.0)
                            .animation(
                                LunaFocusStyle.calmEaseOut(duration: 0.16, reduceMotion: reduceMotion),
                                value: helperText
                            )
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onChange(of: focusedHeroAction) { _, focused in
            if focused != nil {
                onHeroInteracted?()
            }
        }
        .defaultFocus($focusedHeroAction, prefersDefaultPlayFocus ? .play : nil, priority: .userInitiated)
        .focusScope(heroActionsNamespace)
        .focusSection()
        .onChange(of: focusPlayNonce) { _, newNonce in
            guard newNonce > 0 else { return }
            onClearOverviewFocus()
            focusedHeroAction = .play
        }
        .onPlayPauseCommand {
            onHeroInteracted?()
            onPlay()
        }
        .task(id: item.itemId) {
            guard prefersDefaultPlayFocus, !didApplyInitialPlayFocus else { return }
            onClearOverviewFocus()
            focusedHeroAction = .play
            for delayNs: UInt64 in [16_000_000, 48_000_000, 140_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled, prefersDefaultPlayFocus, !didApplyInitialPlayFocus else { return }
                if focusedHeroAction != nil {
                    didApplyInitialPlayFocus = true
                    return
                }
                onClearOverviewFocus()
                focusedHeroAction = .play
            }
            didApplyInitialPlayFocus = true
        }
    }
}
