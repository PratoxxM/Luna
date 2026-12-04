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

        SettingsSectionPanel(title: LunaCopy.settingsTabAdvancedTitle) {
            LunaControlRow(
                title: "Meny-skjermmodus",
                subtitle: comfort.menuDisplayMode.shortDescription,
                axis: .vertical
            ) {
                HStack(spacing: 10) {
                    ForEach(MenuDisplayMode.allCases) { mode in
                        LunaPillButton(
                            mode.displayTitle,
                            isSelected: comfort.menuDisplayMode == mode,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            comfort.menuDisplayMode = mode
                        }
                    }
                }
            }

            LunaListDivider()

            LunaControlRow(
                title: "MetalFX 4K-oppskalering",
                subtitle: comfort.lowResUpscaleMode.shortDescription,
                axis: .horizontal
            ) {
                HStack(spacing: 10) {
                    ForEach(LowResUpscaleMode.allCases) { mode in
                        LunaPillButton(
                            mode.displayTitle,
                            isSelected: comfort.lowResUpscaleMode == mode,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            comfort.lowResUpscaleMode = mode
                        }
                    }
                }
            }

            LunaListDivider()

            LunaControlRow(
                title: comfort.speakerLayoutOverride.headerSummary(forAutoLayout: comfort.roomAutoSpeakerLayout),
                subtitle: "Auto tilpasser til rommet · 5.1.2 / 7.1.4 Atmos · Stereo 2.0 for TV-høyttalere",
                axis: .horizontal
            ) {
                HStack(spacing: 10) {
                    ForEach(SpeakerLayoutOverrideMode.allCases) { mode in
                        LunaPillButton(
                            mode.quickPillTitle,
                            isSelected: comfort.speakerLayoutOverride == mode,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            comfort.speakerLayoutOverride = mode
                        }
                    }
                }
            }

            LunaListDivider()

            LunaControlRow(
                title: "Dolby Vision P7 FEL",
                axis: .horizontal
            ) {
                HStack(spacing: 10) {
                    ForEach(DualLayerOverrideMode.allCases) { mode in
                        LunaPillButton(
                            mode.displayTitle,
                            isSelected: comfort.dualLayerOverride == mode,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            comfort.dualLayerOverride = mode
                        }
                    }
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
