import SwiftUI

struct SettingsAdvancedSectionView: View {
    private enum AudioSyncFocus: Hashable {
        case minus
        case reset
        case plus
    }

    @Environment(ComfortPreferences.self) private var comfort
    @FocusState private var syncFocus: AudioSyncFocus?

    var body: some View {
        @Bindable var comfort = comfort
        let isNonZeroDelay = comfort.audioDelayMs != 0
        let syncTitle = PlaybackSyncTimingPolicy.headerTitle(
            baseTitle: "Fast lydsynk (HDMI / eARC)",
            delayMs: comfort.audioDelayMs
        )

        VStack(alignment: .leading, spacing: LunaTokens.Layout.sectionGap) {
            SettingsSectionPanel(title: "Bilde og oppskalering") {
                LunaControlRow(
                    title: "Meny-skjermmodus",
                    subtitle: comfort.menuDisplayMode.shortDescription,
                    axis: .vertical
                ) {
                    LunaSegmentedControl(
                        options: MenuDisplayMode.allCases.map {
                            LunaSegmentedOption($0, title: $0.displayTitle)
                        },
                        selection: comfort.menuDisplayMode
                    ) { mode in
                        comfort.menuDisplayMode = mode
                    }
                }

                LunaListDivider()

                LunaControlRow(
                    title: "MetalFX 4K-oppskalering",
                    subtitle: comfort.lowResUpscaleMode.shortDescription,
                    axis: .horizontal
                ) {
                    LunaSegmentedControl(
                        options: LowResUpscaleMode.allCases.map {
                            LunaSegmentedOption($0, title: $0.displayTitle)
                        },
                        selection: comfort.lowResUpscaleMode
                    ) { mode in
                        comfort.lowResUpscaleMode = mode
                    }
                }

                LunaListDivider()

                LunaControlRow(
                    title: "Dolby Vision P7 FEL",
                    axis: .vertical
                ) {
                    LunaSegmentedControl(
                        options: DualLayerOverrideMode.allCases.map {
                            LunaSegmentedOption($0, title: $0.displayTitle)
                        },
                        selection: comfort.dualLayerOverride
                    ) { mode in
                        comfort.dualLayerOverride = mode
                    }
                }
            }

            SettingsSectionPanel(title: "Lyd og diagnostikk") {
                LunaControlRow(
                    title: comfort.speakerLayoutOverride.headerSummary(forAutoLayout: comfort.roomAutoSpeakerLayout),
                    subtitle: "Auto tilpasser til rommet · 5.1.2 / 7.1.4 Atmos · Stereo 2.0 for TV-høyttalere",
                    axis: .horizontal
                ) {
                    LunaSegmentedControl(
                        options: SpeakerLayoutOverrideMode.allCases.map {
                            LunaSegmentedOption($0, title: $0.quickPillTitle)
                        },
                        selection: comfort.speakerLayoutOverride,
                        compact: true
                    ) { mode in
                        comfort.speakerLayoutOverride = mode
                    }
                }

                LunaListDivider()

                LunaControlRow(
                    title: syncTitle,
                    subtitle: "Negativ verdi sender lyden tidligere · gjelder alle avspillinger på denne Apple TV-en",
                    axis: .vertical
                ) {
                    HStack(spacing: 10) {
                        LunaPillButton("−25 ms", prominence: .glassPill, size: .compact) {
                            comfort.adjustAudioDelay(byMs: -PlaybackSyncTimingPolicy.audioStepMs)
                        }
                        .focused($syncFocus, equals: .minus)

                        if isNonZeroDelay {
                            LunaPillButton(
                                LunaCopy.audioSyncResetTitle,
                                isSelected: true,
                                prominence: .glassPill,
                                size: .compact
                            ) {
                                syncFocus = .plus
                                comfort.resetAudioDelay()
                                Task { @MainActor in
                                    await Task.yield()
                                    if syncFocus != .plus && syncFocus != .minus {
                                        syncFocus = .plus
                                    }
                                    for delayNs: UInt64 in [16_000_000, 48_000_000] {
                                        try? await Task.sleep(nanoseconds: delayNs)
                                        guard !Task.isCancelled else { return }
                                        if syncFocus != .plus && syncFocus != .minus {
                                            syncFocus = .plus
                                        } else {
                                            return
                                        }
                                    }
                                }
                            }
                            .focused($syncFocus, equals: .reset)
                        }

                        LunaPillButton("+25 ms", prominence: .glassPill, size: .compact) {
                            comfort.adjustAudioDelay(byMs: PlaybackSyncTimingPolicy.audioStepMs)
                        }
                        .focused($syncFocus, equals: .plus)
                    }
                    .focusSection()
                }

                LunaListDivider()

                SettingsToggleRowButton(
                    title: LunaCopy.playerDiagnosticsHUDTitle,
                    isOn: $comfort.showNerdHUD
                )
            }
        }
    }
}
