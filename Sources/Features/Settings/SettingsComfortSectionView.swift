import SwiftUI
import AetherBridge

struct SettingsRoomDisplaySectionView: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(ComfortPreferences.self) private var comfort

    let caps: DisplayCapabilities

    var body: some View {
        @Bindable var comfort = comfort

        SettingsSectionPanel(title: "Rom og skjerm") {
            if sessionStore.isRoomUnassigned {
                LunaInfoRow(
                    title: "Rom ikke valgt",
                    value: "Velg rom i listen under"
                )
                LunaListDivider()
            }

            LunaControlRow(
                title: "Romprofil",
                subtitle: roomProfileStatusSubtitle,
                axis: .vertical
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

            let matchingProfileCount = Dictionary(
                grouping: sessionStore.availableRooms,
                by: \.hardwareProfile
            ).mapValues(\.count)

            ForEach(sessionStore.availableRooms) { room in
                let isSelected = !sessionStore.isRoomUnassigned &&
                    sessionStore.hardwareProfile == room.hardwareProfile &&
                    (sessionStore.roomName == room.roomName || (matchingProfileCount[room.hardwareProfile] ?? 0) == 1)
                let fallbackPreset = HardwareProfilePreset(rawValue: room.hardwareProfile)
                let eqLabel = LunaCopy.roomEquipmentLabel(
                    hardwareProfile: room.hardwareProfile,
                    roomName: room.roomName,
                    serverLabel: room.equipmentLabel
                )
                LunaListRow(
                    title: room.label ?? fallbackPreset?.displayTitle ?? room.roomName,
                    subtitle: room.description ?? eqLabel,
                    isSelected: isSelected
                ) {
                    if comfort.roomProfileLock != .auto {
                        comfort.roomProfileLock = (room.hardwareProfile == HardwareProfilePreset.hdr10512.rawValue)
                            ? .stua
                            : .kjellerstua
                    }
                    sessionStore.setRoomAndProfile(
                        roomName: room.roomName,
                        hardwareProfile: room.hardwareProfile
                    )
                }

                LunaListDivider()
            }

            LunaControlRow(
                title: comfort.speakerLayoutOverride.headerSummary(forAutoLayout: roomAutoSpeakerLayout),
                subtitle: "Auto tilpasser til rommet · 5.1.2 / 7.1.4 Atmos · Stereo 2.0 for TV-høyttalere",
                axis: .vertical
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
                title: "MetalFX 4K-oppskalering",
                subtitle: comfort.lowResUpscaleMode.shortDescription,
                axis: .vertical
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

            SettingsToggleRowButton(
                title: "1080p SDR → 4K (Lanczos)",
                subtitle: comfort.lowResUpscaleMode == .animeLineArt
                    ? "Overstyres av Animasjon (Anime4K 2×)"
                    : "Skalerer 1080p SDR til 4K · 4K og HDR urørt",
                isOn: $comfort.upscalesFullHDVideo
            )

            LunaListDivider()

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

            LunaInfoRow(title: "Skjermen støtter", value: activeVideoModeSummary)
        }
    }

    private var roomAutoSpeakerLayout: String {
        comfort.roomAutoSpeakerLayout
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

    private var activeVideoModeSummary: String {
        var modes: [String] = []
        if caps.supportsDolbyVision { modes.append("Dolby Vision") }
        if caps.supportsHDR10 { modes.append("HDR10") }
        if caps.supportsHLG { modes.append("HLG") }
        if modes.isEmpty { modes.append("SDR") }
        if !caps.supportsDolbyVision && caps.supportsHDR10 {
            return "\(modes.joined(separator: " / ")) · HDR10+ aktiveres dynamisk i spiller"
        }
        return modes.joined(separator: " / ")
    }
}

struct SettingsSubtitlesSectionView: View {
    @Environment(ComfortPreferences.self) private var comfort

    var body: some View {
        @Bindable var comfort = comfort

        SettingsSectionPanel(title: "Undertekster") {
            LunaControlRow(
                title: "Kveldslys",
                subtitle: "\(comfort.hdrSubtitlePreset.settingsDescription) · Gjelder både SDR, HDR og Dolby Vision",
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

struct SettingsPlaybackSectionView: View {
    @Environment(ComfortPreferences.self) private var comfort

    var body: some View {
        @Bindable var comfort = comfort

        SettingsSectionPanel(title: "Avspilling") {
            LunaControlRow(
                title: "Lydmodus",
                subtitle: comfort.audioEnhancement.subtitle,
                axis: .vertical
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

            LunaInfoRow(
                title: "Siri Remote-spoling",
                value: "Kun ved pause · adaptiv · hold ring"
            )
        }
    }
}
