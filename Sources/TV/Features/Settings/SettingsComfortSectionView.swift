import SwiftUI
import LunaEngine

struct SettingsAudioVideoSectionView: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(ComfortPreferences.self) private var comfort

    let caps: LunaDisplayCapabilities

    init(caps: LunaDisplayCapabilities) {
        self.caps = caps
    }

    nonisolated static func roomProfileNaturalSubtitle(
        lockMode: RoomProfileLockMode,
        supportsDolbyVision: Bool,
        supportsHDR10: Bool,
        supportsHLG: Bool,
        activeRoomName: String,
        speakerLayout: String,
        supportsAtmos: Bool? = nil
    ) -> (prefix: String, detail: String) {
        let prefix = lockMode == .auto ? "Oppdaget automatisk: " : "Låst til "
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
        let layoutDisplay: String = {
            if (supportsAtmos == true || supportsDolbyVision || supportsHDR10),
               (layout == "5.1.2" || layout == "7.1.4") {
                return "Atmos \(layout)"
            }
            return layout
        }()
        let detailParts = [resolvedRoom, hdmiLabel, layoutDisplay].filter { !$0.isEmpty }
        return (prefix, detailParts.joined(separator: "\u{00A0}· "))
    }

    var body: some View {
        @Bindable var comfort = comfort
        let naturalStatus = Self.roomProfileNaturalSubtitle(
            lockMode: comfort.roomProfileLock,
            supportsDolbyVision: caps.supportsDolbyVision,
            supportsHDR10: caps.supportsHDR10,
            supportsHLG: caps.supportsHLG,
            activeRoomName: sessionStore.roomName,
            speakerLayout: comfort.effectiveSpeakerLayout,
            supportsAtmos: sessionStore.detectedDeviceCapabilities.supportsAtmos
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
                        Text(naturalStatus.prefix)
                            .foregroundStyle(LunaTheme.sandMuted.opacity(0.76))
                        Text(naturalStatus.detail)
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
                    subtitle: LunaCopy.autoPlayNextEpisodeSubtitle,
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
    nonisolated static let kveldslysRowAxis: Axis = .horizontal

    @Environment(ComfortPreferences.self) private var comfort

    var caps: LunaDisplayCapabilities = LunaPlaybackEngine.displayCapabilities
    var activeRoomName: String = ""
    var activeHardwareProfile: String = ""

    var body: some View {
        @Bindable var comfort = comfort
        let previewProfile = LunaRoomProfileResolver.resolveDisplayProfile(
            roomLock: comfort.roomProfileLock.lunaRoomLock,
            displayCapabilities: caps,
            sessionRoomName: activeRoomName,
            sessionHardwareProfile: activeHardwareProfile
        )
        let previewDynamicRange: LunaDynamicRangeState = {
            switch previewProfile.kind {
            case .kjellerstua:
                return .confirmed(.dolbyVision)
            case .stua:
                return .confirmed(.hdr10Plus)
            case .standard, .mobileHeadphone, .mobileSpeaker:
                if caps.supportsDolbyVision { return .confirmed(.dolbyVision) }
                if caps.supportsHDR10 || caps.supportsHDR { return .confirmed(.hdr10) }
                if caps.supportsHLG { return .confirmed(.hlg) }
                return .confirmed(.sdr)
            }
        }()

        VStack(alignment: .leading, spacing: LunaTokens.Layout.sectionGap) {
            SettingsSectionPanel(title: "Utseende") {
                SettingsSubtitlePreviewStripView(
                    comfort: comfort,
                    roomProfile: previewProfile,
                    dynamicRangeState: previewDynamicRange
                )

                LunaListDivider()

                LunaControlRow(
                    title: "Kveldslys",
                    subtitle: comfort.hdrSubtitlePreset.settingsDescription,
                    axis: Self.kveldslysRowAxis,
                    subtitleLineLimit: 2
                ) {
                    LunaSegmentedControl(
                        options: HDRSubtitlePreset.allCases.map {
                            LunaSegmentedOption($0, title: $0.compactPillLabel)
                        },
                        selection: comfort.hdrSubtitlePreset,
                        compact: true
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
