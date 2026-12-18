import SwiftUI
import AetherBridge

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
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        } else {
            HStack(alignment: .center, spacing: 12) {
                Text("Kveldslys · \(comfort.hdrSubtitlePreset.shortTitle)")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                    .lineLimit(1)

                Spacer(minLength: 12)

                HStack(spacing: 8) {
                    ForEach(HDRSubtitlePreset.allCases) { preset in
                        LunaPillButton(
                            preset.compactPillLabel,
                            isSelected: comfort.hdrSubtitlePreset == preset,
                            emphasizedSelection: true,
                            prominence: .glassPill,
                            size: .compact,
                            hdrSafe: true
                        ) {
                            comfort.hdrSubtitlePreset = preset
                            onKveldslysChanged()
                        }
                        .focused($focusedItemID, equals: "sub-kveldslys-\(preset.rawValue)")
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .focusSection()
        }

        syncDelayStepperRow(
            headerTitle: PlaybackSyncTimingPolicy.headerTitle(
                baseTitle: "Tekstsynk",
                delayMs: track.subtitleDelayMs
            ),
            subtitleNotice: hasActiveSubtitle ? nil : LunaCopy.autoAlignSelectTrackFirst,
            minusLabel: "−50 ms",
            plusLabel: "+50 ms",
            isNonZero: track.subtitleDelayMs != 0,
            isEnabled: hasActiveSubtitle,
            focusPrefix: "sub-sync",
            onMinus: { track.adjustSubtitleDelay(byMs: -PlaybackSyncTimingPolicy.subtitleStepMs) },
            onReset: { track.resetSubtitleDelay() },
            onPlus: { track.adjustSubtitleDelay(byMs: PlaybackSyncTimingPolicy.subtitleStepMs) }
        )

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

            HStack(spacing: 8) {
                ForEach(AudioEnhancementMode.allCases) { mode in
                    let rowID = "aud-mode-\(mode.rawValue)"
                    LunaPillButton(
                        mode.displayTitle,
                        isSelected: track.audioEnhancement == mode,
                        emphasizedSelection: true,
                        prominence: .glassPill,
                        size: .compact,
                        hdrSafe: true
                    ) {
                        track.setAudioEnhancement(mode)
                    }
                    .id(rowID)
                    .focused($focusedItemID, equals: rowID)
                    .prefersDefaultFocus(preferredActiveItemID == rowID, in: panelFocusNamespace)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 12)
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

            HStack(spacing: 8) {
                ForEach(SpeakerLayoutOverrideMode.quickPanelCases) { mode in
                    let isSelected = (comfort.speakerLayoutOverride == mode)
                    LunaPillButton(
                        mode.quickPillTitle,
                        isSelected: isSelected,
                        emphasizedSelection: true,
                        prominence: .glassPill,
                        size: .compact,
                        hdrSafe: true
                    ) {
                        track.setSpeakerLayoutLive(mode)
                    }
                    .focused($focusedItemID, equals: "aud-layout-\(mode.rawValue)")
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .focusSection()

        syncDelayStepperRow(
            headerTitle: PlaybackSyncTimingPolicy.headerTitle(
                baseTitle: "Lydsynk",
                delayMs: track.audioDelayMs
            ),
            subtitleNotice: track.wirelessAudioDelayNotice,
            minusLabel: "−25 ms",
            plusLabel: "+25 ms",
            isNonZero: track.audioDelayMs != 0,
            focusPrefix: "aud-sync",
            onMinus: { track.adjustAudioDelay(byMs: -PlaybackSyncTimingPolicy.audioStepMs) },
            onReset: { track.resetAudioDelay() },
            onPlus: { track.adjustAudioDelay(byMs: PlaybackSyncTimingPolicy.audioStepMs) }
        )
    }

    // MARK: - Unified Millisecond Sync Row

    func syncDelayStepperRow(
        headerTitle: String,
        subtitleNotice: String?,
        minusLabel: String,
        plusLabel: String,
        isNonZero: Bool,
        isEnabled: Bool = true,
        focusPrefix: String,
        onMinus: @escaping () -> Void,
        onReset: @escaping () -> Void,
        onPlus: @escaping () -> Void
    ) -> some View {
        let minusID = "\(focusPrefix)-minus"
        let zeroID = "\(focusPrefix)-zero"
        let plusID = "\(focusPrefix)-plus"

        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(headerTitle)
                    .font(LunaTheme.Font.subtitle.monospacedDigit())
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

            HStack(spacing: 8) {
                if isNonZero {
                    LunaPillButton("Nullstill", isSelected: true, prominence: .glassPill, size: .compact, hdrSafe: true) {
                        focusedItemID = plusID
                        onReset()
                        syncResetFocusTask?.cancel()
                        syncResetFocusTask = Task { @MainActor in
                            await Task.yield()
                            guard !Task.isCancelled else { return }
                            if focusedItemID != plusID && focusedItemID != minusID {
                                focusedItemID = plusID
                            }
                            for delayNs: UInt64 in [16_000_000, 48_000_000] {
                                try? await Task.sleep(nanoseconds: delayNs)
                                guard !Task.isCancelled else { return }
                                if focusedItemID != plusID && focusedItemID != minusID {
                                    focusedItemID = plusID
                                } else {
                                    return
                                }
                            }
                        }
                    }
                    .id(zeroID)
                    .focused($focusedItemID, equals: zeroID)
                }

                LunaPillButton(minusLabel, prominence: .glassPill, size: .compact, hdrSafe: true, action: onMinus)
                    .id(minusID)
                    .focused($focusedItemID, equals: minusID)

                LunaPillButton(plusLabel, prominence: .glassPill, size: .compact, hdrSafe: true, action: onPlus)
                    .id(plusID)
                    .focused($focusedItemID, equals: plusID)
            }
            .fixedSize(horizontal: true, vertical: false)
            .focusSection()
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1.0 : 0.45)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }
}
