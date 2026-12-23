import SwiftUI

extension View {
    /// Intercepts Siri Remote Left/Right on full-width rows to switch directly between adjacent
    /// quick-panel tabs (`Tekst ↔ Lyd ↔ Utgave ↔ Bilde`), while never intercepting
    /// horizontal navigation inside inline pill stripes (`Kveldslys`, `Tekstsynk`, `Lydmodus`,
    /// `Høyttaleroppsett`, `Lydsynk`, `Spillerdiagnostikk`).
    @ViewBuilder
    func quickPanelRowTabSwitch(
        enabled: Bool,
        focusedItemID: String?,
        onSwitchTab: @escaping (QuickPanelHorizontalDirection) -> Void
    ) -> some View {
        if enabled {
            self.onMoveCommand { direction in
                guard !PlayerQuickPanelTab.isHorizontalPillFocusID(focusedItemID) else { return }
                switch direction {
                case .left:
                    onSwitchTab(.left)
                case .right:
                    onSwitchTab(.right)
                default:
                    break
                }
            }
        } else {
            self
        }
    }
}

extension PlayerQuickPanelView {
    // MARK: - Tekst

    @ViewBuilder
    var subtitlesList: some View {
        let track = viewModel.trackController
        let hasActiveSubtitle = (track.activeSubtitleTrackIndex != nil)
        let visibleSubtitles = PlayerDrawerSubtitleOption.filteredForQuickPanel(
            track.drawerSubtitleOptions,
            activeTrackID: track.activeSubtitleTrackIndex
        )

        VStack(alignment: .leading, spacing: 4) {
            LunaSelectableRow(
                title: "Av",
                isSelected: track.activeSubtitleTrackIndex == nil,
                compact: true,
                hdrSafe: true,
                externalIsFocused: focusedItemID == "sub-off"
            ) {
                track.clearSubtitleManually()
                onClose(false)
            }
            .id("sub-off")
            .focused($focusedItemID, equals: "sub-off")
            .prefersDefaultFocus(preferredActiveItemID == "sub-off", in: panelFocusNamespace)

            ForEach(visibleSubtitles) { sub in
                subtitleTrackRow(
                    sub,
                    activeTrackIndex: track.activeSubtitleTrackIndex,
                    onSelect: track.selectSubtitleManually
                )
            }
        }
        .quickPanelRowTabSwitch(
            enabled: canSwitchTabs,
            focusedItemID: focusedItemID,
            onSwitchTab: onSwitchTab
        )

        LunaSelectableRowDivider()
            .padding(.vertical, 4)

        LunaQuickPanelSectionHeader(title: "Justeringer")

        if let lockReason = track.kveldslysLockReason {
            HStack(spacing: 12) {
                Text("Kveldslys · \(comfort.hdrSubtitlePreset.shortTitle)")
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.muted)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(lockReason)
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, LunaTokens.Layout.listRowPadX)
            .padding(.vertical, 6)
        } else {
            HStack(alignment: .center, spacing: 12) {
                Text("Kveldslys · \(comfort.hdrSubtitlePreset.shortTitle)")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                    .lineLimit(1)

                Spacer(minLength: 12)

                LunaSegmentedControl(
                    options: HDRSubtitlePreset.allCases.map {
                        LunaSegmentedOption($0, title: $0.compactPillLabel)
                    },
                    selection: comfort.hdrSubtitlePreset,
                    compact: true,
                    hdrSafe: true,
                    externalFocus: $focusedItemID,
                    focusID: { "sub-kveldslys-\($0.rawValue)" }
                ) { preset in
                    comfort.hdrSubtitlePreset = preset
                    onKveldslysChanged()
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, LunaTokens.Layout.listRowPadX)
            .padding(.vertical, 4)
            .focusSection()
        }

        syncDelayStepperRow(
            headerTitle: "Tekstsynk",
            subtitleNotice: hasActiveSubtitle ? nil : LunaCopy.autoAlignSelectTrackFirst,
            delayMs: track.subtitleDelayMs,
            stepMs: PlaybackSyncTimingPolicy.subtitleStepMs,
            isEnabled: hasActiveSubtitle,
            focusPrefix: "sub-sync",
            onMinus: { track.adjustSubtitleDelay(byMs: -PlaybackSyncTimingPolicy.subtitleStepMs) },
            onReset: { track.resetSubtitleDelay() },
            onPlus: { track.adjustSubtitleDelay(byMs: PlaybackSyncTimingPolicy.subtitleStepMs) }
        )

        LunaSelectableRowDivider()
            .padding(.vertical, 4)

        VStack(alignment: .leading, spacing: 4) {
            LunaSelectableRow(
                title: track.isSearchingSubtitles ? LunaCopy.searchingSubtitlesTitle : LunaCopy.fetchSubtitlesTitle,
                subtitle: track.subtitleSearchStatusMessage,
                leadingSystemImage: "magnifyingglass",
                trailingText: track.isSearchingSubtitles ? "…" : nil,
                compact: true,
                hdrSafe: true,
                externalIsFocused: focusedItemID == "sub-fetch"
            ) {
                track.searchAndAttachSubtitles()
            }
            .id("sub-fetch")
            .focused($focusedItemID, equals: "sub-fetch")

            LunaSelectableRow(
                title: track.isAutoAligningSubtitles ? LunaCopy.autoAligningSubtitlesTitle : LunaCopy.autoAlignSubtitlesTitle,
                subtitle: !hasActiveSubtitle
                    ? LunaCopy.autoAlignSelectTrackFirst
                    : (track.subtitleAutoAlignStatusMessage ?? LunaCopy.autoAlignSubtitleIdle),
                leadingSystemImage: "waveform.path.ecg",
                trailingText: track.isAutoAligningSubtitles ? "…" : nil,
                compact: true,
                hdrSafe: true,
                externalIsFocused: focusedItemID == "sub-auto-align"
            ) {
                track.autoAlignActiveSubtitle()
            }
            .id("sub-auto-align")
            .focused($focusedItemID, equals: "sub-auto-align")
            .disabled(!hasActiveSubtitle || track.isAutoAligningSubtitles)
            .opacity(hasActiveSubtitle ? 1.0 : 0.45)
        }
        .quickPanelRowTabSwitch(
            enabled: canSwitchTabs,
            focusedItemID: focusedItemID,
            onSwitchTab: onSwitchTab
        )
    }

    @ViewBuilder
    private func subtitleTrackRow(
        _ sub: PlayerDrawerSubtitleOption,
        activeTrackIndex: Int?,
        onSelect: @escaping (Int) -> Void
    ) -> some View {
        let rowID = "sub-\(sub.id)"
        let selected = activeTrackIndex == sub.id
        LunaSelectableRow(
            title: sub.quickPanelSingleLineTitle,
            subtitle: nil,
            trailingText: sub.compactSourceBadge,
            isSelected: selected,
            compact: true,
            hdrSafe: true,
            externalIsFocused: focusedItemID == rowID
        ) {
            onSelect(sub.id)
            onClose(false)
        }
        .id(rowID)
        .focused($focusedItemID, equals: rowID)
        .prefersDefaultFocus(preferredActiveItemID == rowID, in: panelFocusNamespace)
    }

    // MARK: - Lyd

    @ViewBuilder
    var audioList: some View {
        let track = viewModel.trackController
        let hasAudioTrackSection = !track.drawerAudioOptions.isEmpty || track.hasNorwegianAudioTrack || track.preferNorwegianAudio

        VStack(alignment: .leading, spacing: 4) {
            if hasAudioTrackSection {
                LunaQuickPanelSectionHeader(title: "Lydspor")
            }

            ForEach(track.drawerAudioOptions) { audio in
                let rowID = "aud-\(audio.id)"
                let selected = track.activeAudioTrackIndex == audio.id
                LunaSelectableRow(
                    title: audio.quickPanelSingleLineTitle,
                    subtitle: nil,
                    isSelected: selected,
                    compact: true,
                    hdrSafe: true,
                    externalIsFocused: focusedItemID == rowID
                ) {
                    track.selectAudioTrack(audio.id)
                    onClose(false)
                }
                .id(rowID)
                .focused($focusedItemID, equals: rowID)
                .prefersDefaultFocus(preferredActiveItemID == rowID, in: panelFocusNamespace)
            }

            if track.hasNorwegianAudioTrack || track.preferNorwegianAudio {
                LunaSelectableRow(
                    title: LunaCopy.norwegianAudioTitle,
                    subtitle: track.preferNorwegianAudio
                        ? LunaCopy.norwegianAudioActiveSubtitle
                        : LunaCopy.norwegianAudioInactiveSubtitle,
                    trailingToggleState: track.preferNorwegianAudio,
                    compact: true,
                    hdrSafe: true,
                    externalIsFocused: focusedItemID == "aud-norwegian-toggle"
                ) {
                    track.togglePreferNorwegianAudio()
                }
                .id("aud-norwegian-toggle")
                .focused($focusedItemID, equals: "aud-norwegian-toggle")
            }
        }
        .quickPanelRowTabSwitch(
            enabled: canSwitchTabs,
            focusedItemID: focusedItemID,
            onSwitchTab: onSwitchTab
        )

        if hasAudioTrackSection {
            LunaSelectableRowDivider()
                .padding(.vertical, 6)
        }

        LunaQuickPanelSectionHeader(title: "Tilpasning")

        HStack(alignment: .center, spacing: 16) {
            Text("Lydmodus")
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                .lineLimit(1)

            Spacer(minLength: 12)

            LunaSegmentedControl(
                options: AudioEnhancementMode.allCases.map {
                    LunaSegmentedOption($0, title: $0.displayTitle)
                },
                selection: track.audioEnhancement,
                compact: true,
                hdrSafe: true,
                externalFocus: $focusedItemID,
                focusID: { "aud-mode-\($0.rawValue)" },
                defaultFocusID: preferredActiveItemID,
                defaultFocusNamespace: panelFocusNamespace
            ) { mode in
                track.setAudioEnhancement(mode)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, LunaTokens.Layout.listRowPadX)
        .padding(.vertical, 4)
        .focusSection()

        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Høyttaleroppsett")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                    .lineLimit(1)

                if let binauralNotice = track.binauralAudioStatusNotice {
                    Text(binauralNotice)
                        .font(LunaTheme.Font.badge)
                        .foregroundStyle(LunaTheme.muted)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 12)

            LunaSegmentedControl(
                options: SpeakerLayoutOverrideMode.quickPanelCases.map {
                    LunaSegmentedOption($0, title: $0.quickPillTitle)
                },
                selection: comfort.speakerLayoutOverride,
                compact: true,
                hdrSafe: true,
                externalFocus: $focusedItemID,
                focusID: { "aud-layout-\($0.rawValue)" }
            ) { mode in
                track.setSpeakerLayoutLive(mode)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, LunaTokens.Layout.listRowPadX)
        .padding(.vertical, 4)
        .focusSection()

        syncDelayStepperRow(
            headerTitle: "Lydsynk",
            subtitleNotice: track.wirelessAudioDelayNotice,
            delayMs: track.audioDelayMs,
            stepMs: PlaybackSyncTimingPolicy.audioStepMs,
            focusPrefix: "aud-sync",
            onMinus: { track.adjustAudioDelay(byMs: -PlaybackSyncTimingPolicy.audioStepMs) },
            onReset: { track.resetAudioDelay() },
            onPlus: { track.adjustAudioDelay(byMs: PlaybackSyncTimingPolicy.audioStepMs) }
        )

        LunaSelectableRowDivider()
            .padding(.vertical, 6)

        sleepTimerRow
    }

    private var sleepTimerRow: some View {
        let timer = viewModel.sleepTimer
        return LunaSelectableRow(
            title: "Sovetimer",
            subtitle: timer.selection.isActive ? timer.selection.displayTitle : nil,
            trailingText: timer.remainingBadgeText ?? SleepTimerOption.off.displayTitle,
            compact: true,
            hdrSafe: true,
            externalIsFocused: focusedItemID == "aud-sleep"
        ) {
            timer.select(timer.selection.next(includesAfterEpisode: viewModel.activeSession?.nextEpisode != nil))
        }
        .id("aud-sleep")
        .focused($focusedItemID, equals: "aud-sleep")
        .quickPanelRowTabSwitch(
            enabled: canSwitchTabs,
            focusedItemID: focusedItemID,
            onSwitchTab: onSwitchTab
        )
    }

    // MARK: - Unified Millisecond Sync Row

    func syncDelayStepperRow(
        headerTitle: String,
        subtitleNotice: String?,
        delayMs: Int,
        stepMs: Int,
        isEnabled: Bool = true,
        focusPrefix: String,
        onMinus: @escaping () -> Void,
        onReset: @escaping () -> Void,
        onPlus: @escaping () -> Void
    ) -> some View {
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(headerTitle)
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                    .lineLimit(1)

                if let subtitleNotice, !subtitleNotice.isEmpty {
                    Text(subtitleNotice)
                        .font(LunaTheme.Font.badge)
                        .foregroundStyle(LunaTheme.muted)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            LunaInlineSyncStepper(
                offsetMs: delayMs,
                stepMs: stepMs,
                compact: true,
                isHDRSafe: true,
                isEnabled: isEnabled,
                externalFocus: $focusedItemID,
                focusPrefix: focusPrefix,
                onMinus: onMinus,
                onReset: onReset,
                onPlus: onPlus
            )
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, LunaTokens.Layout.listRowPadX)
        .padding(.vertical, 4)
    }
}
