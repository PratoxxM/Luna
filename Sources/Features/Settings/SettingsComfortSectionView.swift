import SwiftUI
import AetherBridge

struct SettingsAudioVideoSectionView: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(ComfortPreferences.self) private var comfort

    let caps: DisplayCapabilities

    var body: some View {
        @Bindable var comfort = comfort

        SettingsSectionPanel(title: LunaCopy.settingsTabAudioAndVideoTitle) {
            LunaControlRow(
                title: "Romprofil",
                subtitle: roomProfileStatusSubtitle,
                axis: .horizontal
            ) {
                HStack(spacing: 10) {
                    ForEach(RoomProfileLockMode.allCases) { mode in
                        LunaPillButton(
                            mode.displayTitle,
                            isSelected: comfort.roomProfileLock == mode,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            comfort.roomProfileLock = mode
                        }
                    }
                }
            }

            LunaListDivider()

            LunaControlRow(
                title: "Lydmodus",
                subtitle: comfort.audioEnhancement.subtitle,
                axis: .horizontal
            ) {
                HStack(spacing: 10) {
                    ForEach(AudioEnhancementMode.allCases) { mode in
                        LunaPillButton(
                            mode.displayTitle,
                            isSelected: comfort.audioEnhancement == mode,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            comfort.audioEnhancement = mode
                        }
                    }
                }
            }

            LunaListDivider()

            SettingsToggleRowButton(
                title: "Auto-spill neste episode",
                isOn: $comfort.autoPlayNextEpisode
            )

            LunaListDivider()

            LunaControlRow(
                title: LunaCopy.skipStepSettingTitle,
                subtitle: LunaCopy.skipStepSettingSubtitle,
                axis: .horizontal
            ) {
                HStack(spacing: 10) {
                    ForEach(SkipStepPreset.allCases) { preset in
                        LunaPillButton(
                            preset.displayTitle,
                            isSelected: comfort.skipStep == preset,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            comfort.skipStep = preset
                        }
                    }
                }
            }

            LunaListDivider()

            SettingsToggleRowButton(
                title: LunaCopy.hideEpisodeSpoilersTitle,
                subtitle: LunaCopy.hideEpisodeSpoilersSubtitle,
                isOn: $comfort.hideEpisodeSpoilers
            )
        }
    }

    private var roomProfileStatusSubtitle: String {
        LunaCopy.roomProfileStatusSubtitle(
            lockMode: comfort.roomProfileLock,
            supportsDolbyVision: caps.supportsDolbyVision,
            supportsHDR10: caps.supportsHDR10,
            supportsHLG: caps.supportsHLG,
            activeRoomName: sessionStore.roomName,
            speakerLayout: comfort.effectiveSpeakerLayout
        )
    }
}

struct SettingsSubtitlesSectionView: View {
    @Environment(ComfortPreferences.self) private var comfort

    var body: some View {
        @Bindable var comfort = comfort

        SettingsSectionPanel(title: LunaCopy.settingsTabSubtitlesTitle) {
            LunaControlRow(
                title: "Kveldslys",
                subtitle: comfort.hdrSubtitlePreset.settingsDescription,
                axis: .vertical
            ) {
                HStack(spacing: 10) {
                    ForEach(HDRSubtitlePreset.allCases) { preset in
                        LunaPillButton(
                            preset.displayTitle,
                            isSelected: comfort.hdrSubtitlePreset == preset,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            comfort.hdrSubtitlePreset = preset
                        }
                    }
                }
            }

            LunaListDivider()

            LunaControlRow(title: "Tekststørrelse", axis: .horizontal) {
                HStack(spacing: 10) {
                    ForEach(SubtitleFontSizePreset.allCases) { sz in
                        LunaPillButton(
                            sz.displayTitle,
                            isSelected: comfort.subtitleFontSize == sz,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            comfort.subtitleFontSize = sz
                        }
                    }
                }
            }

            LunaListDivider()

            LunaControlRow(title: "Tekstbakgrunn", axis: .horizontal) {
                HStack(spacing: 10) {
                    ForEach(SubtitleBoxOpacityPreset.allCases) { box in
                        LunaPillButton(
                            box.displayTitle,
                            isSelected: comfort.subtitleBoxOpacity == box,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            comfort.subtitleBoxOpacity = box
                        }
                    }
                }
            }

            LunaListDivider()

            LunaControlRow(
                title: LunaCopy.subtitlePlacementTitle,
                subtitle: LunaCopy.subtitlePlacementSubtitle,
                axis: .horizontal
            ) {
                HStack(spacing: 10) {
                    ForEach(SubtitlePlacementMode.allCases) { mode in
                        LunaPillButton(
                            mode.displayTitle,
                            isSelected: comfort.subtitlePlacement == mode,
                            prominence: .glassPill,
                            size: .compact
                        ) {
                            comfort.subtitlePlacement = mode
                        }
                    }
                }
            }

            LunaListDivider()

            SettingsToggleRowButton(
                title: "Smarte språkregler",
                subtitle: "Norsk tale uten tekst · utenlandsk tale med norsk/engelsk tekst",
                isOn: $comfort.smartNordicSubtitleRule
            )

            LunaListDivider()

            SettingsToggleRowButton(
                title: "Konverter bildetekst med Vision OCR",
                subtitle: "Apple TV 4K (A19) · Gjør PGS/VobSub-dialog om til skarp tekst med Kveldslys",
                isOn: $comfort.recognizesBitmapSubtitleText
            )
        }
    }
}
