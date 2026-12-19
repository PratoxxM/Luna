import SwiftUI
import AetherBridge

struct SettingsAudioVideoSectionView: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(ComfortPreferences.self) private var comfort

    let caps: DisplayCapabilities

    nonisolated static func roomProfileBadgeLabels(
        lockMode: RoomProfileLockMode,
        supportsDolbyVision: Bool,
        supportsHDR10: Bool,
        supportsHLG: Bool,
        activeRoomName: String,
        speakerLayout: String
    ) -> (hdmi: String, active: String) {
        let hdmiLabel: String = {
            if supportsDolbyVision { return "Dolby Vision" }
            if supportsHDR10 { return "HDR10+" }
            if supportsHLG { return "HLG" }
            return "SDR"
        }()
        let room = activeRoomName.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedRoom: String = {
            switch lockMode {
            case .stua: return "Stua"
            case .kjellerstua: return "Kjellerstua"
            case .auto: return room.isEmpty ? "Standard" : room
            }
        }()
        let layout = speakerLayout.trimmingCharacters(in: .whitespacesAndNewlines)
        let activeValue = layout.isEmpty ? resolvedRoom : "\(resolvedRoom) \(layout)"
        return ("HDMI: \(hdmiLabel)", "Aktiv: \(activeValue)")
    }

    nonisolated static func roomProfileStatusLine(badges: (hdmi: String, active: String)) -> String {
        "\(badges.hdmi)\u{00A0}· \(badges.active)"
    }

    var body: some View {
        @Bindable var comfort = comfort
        let badges = Self.roomProfileBadgeLabels(
            lockMode: comfort.roomProfileLock,
            supportsDolbyVision: caps.supportsDolbyVision,
            supportsHDR10: caps.supportsHDR10,
            supportsHLG: caps.supportsHLG,
            activeRoomName: sessionStore.roomName,
            speakerLayout: comfort.effectiveSpeakerLayout
        )

        VStack(alignment: .leading, spacing: LunaTokens.Layout.sectionGap) {
            SettingsSectionPanel(title: "Rom og lyd") {
                LunaControlRow(
                    title: "Romprofil",
                    axis: .horizontal
                ) {
                    LunaSegmentedControl(
                        options: RoomProfileLockMode.allCases.map {
                            LunaSegmentedOption($0, title: $0.displayTitle)
                        },
                        selection: comfort.roomProfileLock
                    ) { mode in
                        comfort.roomProfileLock = mode
                    }
                } subtitleContent: {
                    HStack(spacing: 0) {
                        Text(badges.hdmi)
                            .foregroundStyle(LunaTheme.sandMuted.opacity(0.76))
                        Text("\u{00A0}· ")
                            .foregroundStyle(LunaTheme.sandMuted.opacity(0.55))
                        Text(badges.active)
                            .foregroundStyle(LunaTheme.linenPrimary.opacity(0.86))
                    }
                    .font(LunaTheme.Font.subtitle.monospacedDigit())
                    .lineLimit(1)
                    .padding(.top, 2)
                }

                LunaListDivider()

                LunaControlRow(
                    title: "Lydmodus",
                    subtitle: comfort.audioEnhancement.subtitle,
                    axis: .horizontal
                ) {
                    LunaSegmentedControl(
                        options: AudioEnhancementMode.allCases.map {
                            LunaSegmentedOption($0, title: $0.displayTitle)
                        },
                        selection: comfort.audioEnhancement
                    ) { mode in
                        comfort.audioEnhancement = mode
                    }
                }
            }

            SettingsSectionPanel(title: "Avspilling") {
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
                    LunaSegmentedControl(
                        options: SkipStepPreset.allCases.map {
                            LunaSegmentedOption($0, title: $0.displayTitle)
                        },
                        selection: comfort.skipStep
                    ) { preset in
                        comfort.skipStep = preset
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
    }
}

struct SettingsSubtitlesSectionView: View {
    @Environment(ComfortPreferences.self) private var comfort

    var body: some View {
        @Bindable var comfort = comfort

        VStack(alignment: .leading, spacing: LunaTokens.Layout.sectionGap) {
            SettingsSectionPanel(title: "Utseende") {
                LunaControlRow(
                    title: "Kveldslys",
                    subtitle: comfort.hdrSubtitlePreset.settingsDescription,
                    axis: .vertical
                ) {
                    LunaSegmentedControl(
                        options: HDRSubtitlePreset.allCases.map {
                            LunaSegmentedOption($0, title: $0.displayTitle)
                        },
                        selection: comfort.hdrSubtitlePreset
                    ) { preset in
                        comfort.hdrSubtitlePreset = preset
                    }
                }

                LunaListDivider()

                LunaControlRow(title: "Tekststørrelse", axis: .horizontal) {
                    LunaSegmentedControl(
                        options: SubtitleFontSizePreset.allCases.map {
                            LunaSegmentedOption($0, title: $0.displayTitle)
                        },
                        selection: comfort.subtitleFontSize
                    ) { sz in
                        comfort.subtitleFontSize = sz
                    }
                }

                LunaListDivider()

                LunaControlRow(title: "Tekstbakgrunn", axis: .horizontal) {
                    LunaSegmentedControl(
                        options: SubtitleBoxOpacityPreset.allCases.map {
                            LunaSegmentedOption($0, title: $0.displayTitle)
                        },
                        selection: comfort.subtitleBoxOpacity
                    ) { box in
                        comfort.subtitleBoxOpacity = box
                    }
                }

                LunaListDivider()

                LunaControlRow(
                    title: LunaCopy.subtitlePlacementTitle,
                    subtitle: LunaCopy.subtitlePlacementSubtitle,
                    axis: .horizontal
                ) {
                    LunaSegmentedControl(
                        options: SubtitlePlacementMode.allCases.map {
                            LunaSegmentedOption($0, title: $0.displayTitle)
                        },
                        selection: comfort.subtitlePlacement
                    ) { mode in
                        comfort.subtitlePlacement = mode
                    }
                }
            }

            SettingsSectionPanel(title: "Språk og OCR") {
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
}
