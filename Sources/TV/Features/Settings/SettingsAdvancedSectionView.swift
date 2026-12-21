import SwiftUI
import LunaEngine

struct SettingsAdvancedSectionView: View {
    nonisolated static let menuDisplayRowAxis: Axis = .horizontal
    nonisolated static let dualLayerRowAxis: Axis = .horizontal
    nonisolated static let audioSyncRowAxis: Axis = .horizontal
    nonisolated static let audioSyncTitle: String = "Fast lydsynk (HDMI / eARC)"

    @Environment(ComfortPreferences.self) private var comfort
    var caps: LunaDisplayCapabilities = LunaPlaybackEngine.displayCapabilities
    var focus: FocusState<SettingsFocusTarget?>.Binding? = nil
    var onOpenAudioSyncSheet: () -> Void = {}

    var body: some View {
        @Bindable var comfort = comfort
        let availableMenuModes = MenuDisplayMode.availableModes(supportsDolbyVision: caps.supportsDolbyVision)
        let effectiveMenuMode = comfort.menuDisplayMode.effectiveMode(supportsDolbyVision: caps.supportsDolbyVision)

        VStack(alignment: .leading, spacing: LunaTokens.Layout.sectionGap) {
            SettingsSectionPanel(title: "Bilde og oppskalering") {
                bindFocus(
                    SettingsCycleRow(
                        title: "Meny-skjermmodus",
                        subtitle: effectiveMenuMode.shortDescription,
                        options: availableMenuModes,
                        selection: effectiveMenuMode,
                        labelForValue: { $0.displayTitle },
                        isFocused: isRowFocused(.menuDisplayMode),
                        onSelect: { comfort.menuDisplayMode = $0 }
                    ),
                    row: .menuDisplayMode
                )

                LunaListDivider()

                bindFocus(
                    SettingsCycleRow(
                        title: "Bildeoppskalering",
                        subtitle: comfort.lowResUpscaleMode.shortDescription,
                        options: LowResUpscaleMode.allCases,
                        selection: comfort.lowResUpscaleMode,
                        labelForValue: { $0.displayTitle },
                        isFocused: isRowFocused(.lowResUpscaleMode),
                        onSelect: { comfort.lowResUpscaleMode = $0 }
                    ),
                    row: .lowResUpscaleMode
                )

                LunaListDivider()

                bindFocus(
                    SettingsCycleRow(
                        title: "Dolby Vision P7 FEL",
                        subtitle: comfort.dualLayerOverride.shortDescription,
                        options: DualLayerOverrideMode.allCases,
                        selection: comfort.dualLayerOverride,
                        labelForValue: { $0.displayTitle },
                        isFocused: isRowFocused(.dualLayerOverride),
                        onSelect: { comfort.dualLayerOverride = $0 }
                    ),
                    row: .dualLayerOverride
                )
            }

            SettingsSectionPanel(title: "Lyd og diagnostikk") {
                bindFocus(
                    SettingsCycleRow(
                        title: comfort.speakerLayoutOverride.headerSummary(forAutoLayout: comfort.roomAutoSpeakerLayout),
                        subtitle: "Auto tilpasser til rommet · 5.1.2 / 7.1.4 Atmos · Stereo 2.0 for TV-høyttalere",
                        options: SpeakerLayoutOverrideMode.allCases,
                        selection: comfort.speakerLayoutOverride,
                        labelForValue: { $0.quickPillTitle },
                        isFocused: isRowFocused(.speakerLayoutOverride),
                        onSelect: { comfort.speakerLayoutOverride = $0 }
                    ),
                    row: .speakerLayoutOverride
                )

                LunaListDivider()

                bindFocus(
                    LunaListRow(
                        title: Self.audioSyncTitle,
                        subtitle: "Negativ verdi sender lyden tidligere · gjelder alle avspillinger på denne Apple TV-en",
                        trailingText: PlaybackSyncTimingPolicy.formatSignedDelayMs(comfort.audioDelayMs),
                        trailingTextProminent: comfort.audioDelayMs != 0,
                        showsChevron: true,
                        externalIsFocused: focus == nil ? nil : isRowFocused(.audioSync),
                        action: onOpenAudioSyncSheet
                    ),
                    row: .audioSync
                )

                LunaListDivider()

                bindFocus(
                    SettingsToggleRowButton(
                        title: LunaCopy.playerDiagnosticsHUDTitle,
                        isOn: $comfort.showNerdHUD,
                        externalIsFocused: focus == nil ? nil : isRowFocused(.showNerdHUD)
                    ),
                    row: .showNerdHUD
                )
            }
        }
    }

    private func isRowFocused(_ row: SettingsDetailRowID) -> Bool {
        focus?.wrappedValue == .detail(row)
    }

    @ViewBuilder
    private func bindFocus<V: View>(_ view: V, row: SettingsDetailRowID) -> some View {
        if let focus {
            view.focused(focus, equals: .detail(row))
        } else {
            view
        }
    }
}
