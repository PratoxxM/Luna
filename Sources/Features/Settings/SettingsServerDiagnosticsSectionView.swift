import SwiftUI
import LunaEngine

struct SettingsServerDiagnosticsSectionView: View {
    nonisolated static let maintenanceRowsAreDestructive: Bool = false
    nonisolated static let systemSectionSpacing: CGFloat = 22.0

    nonisolated static func clearCacheRowTitle(formattedCacheSize: String, cacheBytes: Int64) -> String {
        cacheBytes > 0 ? "Tøm hurtigbuffer\u{00A0}· \(formattedCacheSize)" : "Tøm hurtigbuffer"
    }

    private enum FallbackEditorFocus: Hashable {
        case row
        case textField
        case save
        case remove
        case cancel
    }

    @Environment(AppSessionStore.self) private var sessionStore

    let cacheBytes: Int64
    @Binding var cacheClearedNotice: Bool
    @Binding var showReconnectDialog: Bool
    let onRefreshCacheMetrics: () async -> Void
    @State private var isEditingFallbackURL: Bool = false
    @State private var fallbackURLDraft: String = ""
    @State private var fallbackURLError: String? = nil
    @State private var cacheNoticeTask: Task<Void, Never>? = nil
    @State private var fallbackFocusTask: Task<Void, Never>? = nil
    @FocusState private var fallbackFocus: FallbackEditorFocus?

    var body: some View {
        VStack(alignment: .leading, spacing: Self.systemSectionSpacing) {
            if let storage = sessionStore.serverStorageSummary,
               storage.nvme != nil || storage.archive != nil {
                SettingsSectionPanel(title: "Lagring på NAS", headerSpacing: 10) {
                    SettingsStorageCapacityCard(storage: storage)
                }
            }

            SettingsSectionPanel(title: "Om denne Apple TV-en", headerSpacing: 10) {
                LunaInfoRow(
                    title: "App og motor",
                    value: "Luna \(AppSessionStore.currentAppVersionDisplayString()) · AetherEngine \(LunaEngineInfo.runtimeVersion)",
                    compact: true
                )
                LunaListDivider()
                LunaInfoRow(
                    title: "Apple TV-maskinvare",
                    value: LunaCopy.a19HardwareSummary(
                        physicalMemoryGB: DeviceHardwareCapabilities.physicalMemoryGB,
                        supportsHardwareAV1: DeviceHardwareCapabilities.supportsHardwareAV1
                    ),
                    compact: true
                )
                LunaListDivider()
                LunaInfoRow(
                    title: "Aktiv rom- og AV-kjede",
                    value: activeAVChainValue,
                    compact: true
                )
                LunaListDivider()
                LunaInfoRow(
                    title: "LunaCore-server",
                    value: sessionStore.serverBaseURL?.absoluteString ?? "Ikke tilkoblet",
                    compact: true
                )
                if let localURL = sessionStore.serverLocalHostnameURL,
                   localURL != sessionStore.serverBaseURL {
                    LunaListDivider()
                    LunaInfoRow(
                        title: "Lokalt mDNS-vertsnavn",
                        value: localURL.absoluteString,
                        compact: true
                    )
                }
                LunaListDivider()
                LunaInfoRow(title: "Bilde- og kataloghurtigbuffer", value: formattedCacheSize, compact: true)
                LunaListDivider()
                LunaListRow(
                    title: "Sekundær serveradresse (fallback)",
                    subtitle: sessionStore.fallbackServerURL?.absoluteString ?? "Brukes kun dersom primærserver ikke svarer",
                    leadingSystemImage: "network",
                    trailingText: sessionStore.fallbackServerURL == nil ? "Ikke satt" : nil,
                    showsChevron: true,
                    externalIsFocused: fallbackFocus == .row,
                    compactVertical: true
                ) {
                    if isEditingFallbackURL {
                        closeFallbackEditorReturningFocusToRow()
                    } else {
                        fallbackURLDraft = sessionStore.fallbackServerURL?.absoluteString ?? ""
                        fallbackURLError = nil
                        isEditingFallbackURL = true
                        fallbackFocusTask?.cancel()
                        fallbackFocusTask = Task { @MainActor in
                            await Task.yield()
                            guard !Task.isCancelled else { return }
                            fallbackFocus = .textField
                            try? await Task.sleep(nanoseconds: 16_000_000)
                            if !Task.isCancelled, isEditingFallbackURL, fallbackFocus == nil {
                                fallbackFocus = .textField
                            }
                        }
                    }
                }
                .focused($fallbackFocus, equals: .row)

                if isEditingFallbackURL {
                    VStack(alignment: .leading, spacing: 12) {
                        LunaTextField(
                            "f.eks. https://lunacore.local:8920",
                            text: $fallbackURLDraft,
                            leadingSystemImage: "link",
                            keyboardType: .URL,
                            returnKeyType: .done,
                            onEditingEnded: {
                                fallbackFocus = .textField
                            },
                            onSubmit: saveFallbackURL
                        )
                        .focused($fallbackFocus, equals: .textField)
                        .frame(maxWidth: 680)

                        if let fallbackURLError {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(LunaTheme.coral)
                                    .frame(width: 8, height: 8)
                                Text(fallbackURLError)
                                    .font(LunaTheme.Font.caption)
                                    .foregroundStyle(LunaTheme.linen)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        HStack(spacing: 12) {
                            LunaPillButton("Lagre", prominence: .primary, size: .compact) {
                                saveFallbackURL()
                            }
                            .focused($fallbackFocus, equals: .save)

                            if sessionStore.fallbackServerURL != nil {
                                LunaPillButton("Fjern", prominence: .glassPill, size: .compact) {
                                    fallbackURLError = nil
                                    sessionStore.setFallbackServerURL(nil)
                                    fallbackURLDraft = ""
                                    closeFallbackEditorReturningFocusToRow()
                                }
                                .focused($fallbackFocus, equals: .remove)
                            }
                            LunaPillButton("Avbryt", prominence: .subtleChip, size: .compact) {
                                closeFallbackEditorReturningFocusToRow()
                            }
                            .focused($fallbackFocus, equals: .cancel)
                        }
                    }
                    .padding(.horizontal, LunaTokens.Layout.listRowPadX)
                    .padding(.vertical, 8)
                    .focusSection()
                    .onExitCommand {
                        closeFallbackEditorReturningFocusToRow()
                    }
                }
            }

            SettingsSectionPanel(title: "Vedlikehold", headerSpacing: 10) {
                LunaListRow(
                    title: Self.clearCacheRowTitle(formattedCacheSize: formattedCacheSize, cacheBytes: cacheBytes),
                    leadingSystemImage: "trash",
                    trailingText: cacheClearedNotice ? "Hurtigbuffer tømt" : nil,
                    trailingTextProminent: cacheClearedNotice,
                    isDestructive: Self.maintenanceRowsAreDestructive,
                    compactVertical: true
                ) {
                    Task {
                        CatalogBrowseMemoryCache.shared.clear()
                        LibraryBrowseMemoryCache.shared.clear()
                        ItemDetailMemoryCache.shared.clear()
                        await DiskSWRStore.clearAllAsync()
                        await ArtworkPipeline.shared.clearAll()
                        LunaPrewarmService.discardPrewarmedSources()
                        LunaPrewarmService.discardRetainedSessionCache()
                        sessionStore.notifyContentMutated()
                        await onRefreshCacheMetrics()
                        cacheNoticeTask?.cancel()
                        cacheClearedNotice = true
                        cacheNoticeTask = Task { @MainActor in
                            try? await Task.sleep(for: .seconds(4))
                            guard !Task.isCancelled else { return }
                            cacheClearedNotice = false
                        }
                    }
                }

                LunaListDivider()

                LunaListRow(
                    title: "Koble til på nytt…",
                    leadingSystemImage: "arrow.triangle.2.circlepath",
                    showsChevron: true,
                    isDestructive: Self.maintenanceRowsAreDestructive,
                    compactVertical: true
                ) {
                    showReconnectDialog = true
                }
            }
        }
        .onDisappear {
            cacheNoticeTask?.cancel()
            cacheNoticeTask = nil
            fallbackFocusTask?.cancel()
            fallbackFocusTask = nil
        }
    }

    private func saveFallbackURL() {
        let trimmed = fallbackURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && ServerFailoverPolicy.normalizeServerURL(trimmed) == nil {
            fallbackURLError = "Oppgi en gyldig http:// eller https:// adresse."
            return
        }
        fallbackURLError = nil
        sessionStore.setFallbackServerURL(trimmed.isEmpty ? nil : trimmed)
        closeFallbackEditorReturningFocusToRow()
    }

    private func closeFallbackEditorReturningFocusToRow() {
        fallbackURLError = nil
        fallbackFocus = .row
        isEditingFallbackURL = false
        fallbackFocusTask?.cancel()
        fallbackFocusTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else { return }
            if fallbackFocus != .row {
                fallbackFocus = .row
            }
            try? await Task.sleep(nanoseconds: 16_000_000)
            if !Task.isCancelled, !isEditingFallbackURL, fallbackFocus == nil {
                fallbackFocus = .row
            }
        }
    }

    private var activeAVChainValue: String {
        let caps = sessionStore.detectedDeviceCapabilities
        let display = LunaPlaybackEngine.displayCapabilities
        return LunaCopy.activeAVChainSummary(
            roomName: sessionStore.roomName,
            hardwareProfile: sessionStore.hardwareProfile,
            speakerLayout: sessionStore.comfort.effectiveSpeakerLayout,
            supportsDolbyVision: caps.supportsDolbyVision ?? display.supportsDolbyVision,
            supportsHDR10: caps.supportsHdr10 ?? display.supportsHDR10,
            supportsHLG: caps.supportsHlg ?? display.supportsHLG,
            supportsAtmos: caps.supportsAtmos,
            maxAudioChannels: caps.maxAudioChannels
        )
    }

    private var formattedCacheSize: String {
        Self.formatMegabytes(cacheBytes)
    }

    private static func formatMegabytes(_ bytes: Int64) -> String {
        LunaByteFormatter.formatBinaryMegabytes(bytes: bytes, decimals: 1)
    }
}
