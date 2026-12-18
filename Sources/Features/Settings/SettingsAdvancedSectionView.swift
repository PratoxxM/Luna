import SwiftUI

struct SettingsAdvancedSectionView: View {
    nonisolated static let menuDisplayRowAxis: Axis = .horizontal
    nonisolated static let dualLayerRowAxis: Axis = .horizontal
    nonisolated static let audioSyncRowAxis: Axis = .horizontal

    @Environment(ComfortPreferences.self) private var comfort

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
                    axis: Self.menuDisplayRowAxis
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
                    title: "Bildeoppskalering",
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
                    subtitle: comfort.dualLayerOverride.shortDescription,
                    axis: Self.dualLayerRowAxis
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
                    axis: Self.audioSyncRowAxis
                ) {
                    LunaSyncStepperControl(
                        minusLabel: "−25 ms",
                        plusLabel: "+25 ms",
                        resetTitle: LunaCopy.audioSyncResetTitle,
                        isNonZero: isNonZeroDelay,
                        compact: true,
                        focusPrefix: "settings-audio-sync",
                        onMinus: { comfort.adjustAudioDelay(byMs: -PlaybackSyncTimingPolicy.audioStepMs) },
                        onReset: { comfort.resetAudioDelay() },
                        onPlus: { comfort.adjustAudioDelay(byMs: PlaybackSyncTimingPolicy.audioStepMs) }
                    )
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
