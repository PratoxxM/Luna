import SwiftUI
import LunaEngine

struct SettingsAudioVideoSectionView: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(ComfortPreferences.self) private var comfort

    let caps: LunaDisplayCapabilities
    var focus: FocusState<SettingsFocusTarget?>.Binding? = nil

    init(caps: LunaDisplayCapabilities, focus: FocusState<SettingsFocusTarget?>.Binding? = nil) {
        self.caps = caps
        self.focus = focus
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
                bindFocus(
                    SettingsCycleRow(
                        title: "Romprofil",
                        options: RoomProfileLockMode.allCases,
                        selection: comfort.roomProfileLock,
                        labelForValue: { $0.displayTitle },
                        isFocused: isRowFocused(.roomProfile),
                        subtitleContent: {
                            HStack(spacing: 0) {
                                Text(naturalStatus.prefix)
                                    .foregroundStyle(LunaTheme.sandMuted.opacity(0.76))
                                Text(naturalStatus.detail)
                                    .foregroundStyle(LunaTheme.linenPrimary.opacity(0.86))
                            }
                            .font(LunaTheme.Font.subtitle.monospacedDigit())
                            .lineLimit(1)
                            .padding(.top, 2)
                        },
                        onSelect: { comfort.roomProfileLock = $0 }
                    ),
                    row: .roomProfile
                )

                LunaListDivider()

                bindFocus(
                    SettingsCycleRow(
                        title: "Lydmodus",
                        subtitle: comfort.audioEnhancement.subtitle,
                        options: AudioEnhancementMode.allCases,
                        selection: comfort.audioEnhancement,
                        labelForValue: { $0.displayTitle },
                        isFocused: isRowFocused(.audioMode),
                        onSelect: { comfort.audioEnhancement = $0 }
                    ),
                    row: .audioMode
                )
            }

            SettingsSectionPanel(title: "Avspilling") {
                bindFocus(
                    SettingsToggleRowButton(
                        title: "Auto-spill neste episode",
                        subtitle: LunaCopy.autoPlayNextEpisodeSubtitle,
                        isOn: $comfort.autoPlayNextEpisode,
                        externalIsFocused: focus == nil ? nil : isRowFocused(.autoPlayNext)
                    ),
                    row: .autoPlayNext
                )

                LunaListDivider()

                bindFocus(
                    SettingsCycleRow(
                        title: LunaCopy.skipStepSettingTitle,
                        subtitle: LunaCopy.skipStepSettingSubtitle,
                        options: SkipStepPreset.allCases,
                        selection: comfort.skipStep,
                        labelForValue: { $0.displayTitle },
                        isFocused: isRowFocused(.skipStep),
                        onSelect: { comfort.skipStep = $0 }
                    ),
                    row: .skipStep
                )

                LunaListDivider()

                bindFocus(
                    SettingsToggleRowButton(
                        title: LunaCopy.hideEpisodeSpoilersTitle,
                        subtitle: LunaCopy.hideEpisodeSpoilersSubtitle,
                        isOn: $comfort.hideEpisodeSpoilers,
                        externalIsFocused: focus == nil ? nil : isRowFocused(.hideSpoilers)
                    ),
                    row: .hideSpoilers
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

struct SettingsSubtitlesSectionView: View {
    nonisolated static let kveldslysRowAxis: Axis = .horizontal

    @Environment(ComfortPreferences.self) private var comfort

    var caps: LunaDisplayCapabilities = LunaPlaybackEngine.displayCapabilities
    var activeRoomName: String = ""
    var activeHardwareProfile: String = ""
    var focus: FocusState<SettingsFocusTarget?>.Binding? = nil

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

                bindFocus(
                    SettingsCycleRow(
                        title: "Kveldslys",
                        subtitle: comfort.hdrSubtitlePreset.settingsDescription,
                        options: HDRSubtitlePreset.allCases,
                        selection: comfort.hdrSubtitlePreset,
                        labelForValue: { $0.compactPillLabel },
                        isFocused: isRowFocused(.hdrSubtitlePreset),
                        onSelect: { comfort.hdrSubtitlePreset = $0 }
                    ),
                    row: .hdrSubtitlePreset
                )

                LunaListDivider()

                bindFocus(
                    SettingsCycleRow(
                        title: "Tekststørrelse",
                        options: SubtitleFontSizePreset.allCases,
                        selection: comfort.subtitleFontSize,
                        labelForValue: { $0.displayTitle },
                        isFocused: isRowFocused(.subtitleFontSize),
                        onSelect: { comfort.subtitleFontSize = $0 }
                    ),
                    row: .subtitleFontSize
                )

                LunaListDivider()

                bindFocus(
                    SettingsCycleRow(
                        title: "Tekstbakgrunn",
                        options: SubtitleBoxOpacityPreset.allCases,
                        selection: comfort.subtitleBoxOpacity,
                        labelForValue: { $0.displayTitle },
                        isFocused: isRowFocused(.subtitleBoxOpacity),
                        onSelect: { comfort.subtitleBoxOpacity = $0 }
                    ),
                    row: .subtitleBoxOpacity
                )

                LunaListDivider()

                bindFocus(
                    SettingsCycleRow(
                        title: LunaCopy.subtitlePlacementTitle,
                        subtitle: LunaCopy.subtitlePlacementSubtitle,
                        options: SubtitlePlacementMode.allCases,
                        selection: comfort.subtitlePlacement,
                        labelForValue: { $0.displayTitle },
                        isFocused: isRowFocused(.subtitlePlacement),
                        onSelect: { comfort.subtitlePlacement = $0 }
                    ),
                    row: .subtitlePlacement
                )
            }

            SettingsSectionPanel(title: "Språk og OCR") {
                bindFocus(
                    SettingsToggleRowButton(
                        title: "Smarte språkregler",
                        subtitle: "Norsk tale uten tekst · utenlandsk tale med norsk/engelsk tekst",
                        isOn: $comfort.smartNordicSubtitleRule,
                        externalIsFocused: focus == nil ? nil : isRowFocused(.smartNordicRule)
                    ),
                    row: .smartNordicRule
                )

                LunaListDivider()

                bindFocus(
                    SettingsToggleRowButton(
                        title: "Konverter bildetekst med Vision OCR",
                        subtitle: "Apple TV 4K (A19) · Gjør PGS/VobSub-dialog om til skarp tekst med Kveldslys",
                        isOn: $comfort.recognizesBitmapSubtitleText,
                        externalIsFocused: focus == nil ? nil : isRowFocused(.visionOCR)
                    ),
                    row: .visionOCR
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
