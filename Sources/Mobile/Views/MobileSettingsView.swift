import SwiftUI

struct MobileSettingsView: View {
    let session: AppSessionStore
    @Binding var routeClassification: AudioRouteClassification
    @Bindable var downloadManager: OfflineDownloadManager
    @State private var binauralOverride: AudioBinauralOverrideMode = PlayerAudioSessionCoordinator.shared.activeRouteClassification().overrideMode
    @State private var showUnpairConfirm = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                audioCard
                playbackCard
                offlineCard
                connectionCard
            }
            .padding(16)
            .padding(.bottom, 28)
            .mobileReadableWidth()
        }
        .background(MobileAmbientBackground())
        .navigationTitle("Innstillinger")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Koble fra LunaCore?", isPresented: $showUnpairConfirm) {
            Button("Koble fra", role: .destructive) {
                session.unpairDevice()
            }
            Button("Avbryt", role: .cancel) {}
        }
        .onAppear {
            let cls = PlayerAudioSessionCoordinator.shared.activeRouteClassification()
            routeClassification = cls
            binauralOverride = cls.overrideMode
        }
    }

    private var audioCard: some View {
        settingsCard(title: "Lyd & Sonos Ace") {
            HStack {
                Text("Aktiv utgang")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.sandMuted)
                Spacer()
                MobileAudioRouteBadge(classification: routeClassification)
            }

            Text(routeClassification.routeSummaryLabel)
                .font(LunaTheme.Font.caption)
                .foregroundStyle(LunaTheme.sandMuted)

            Divider().overlay(LunaTheme.warmSpecular.opacity(0.08))

            VStack(alignment: .leading, spacing: 8) {
                Text("Romlyd (Binaural) for denne utgangen")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.linenPrimary)

                Picker("Romlyd", selection: $binauralOverride) {
                    ForEach(AudioBinauralOverrideMode.allCases) { mode in
                        Text(mode.displayTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: binauralOverride) { _, next in
                    let portUID = routeClassification.primaryOutput?.portUID
                    PlayerAudioSessionCoordinator.shared.binauralPreferenceStore.setOverride(next, forPortUID: portUID)
                    routeClassification = PlayerAudioSessionCoordinator.shared.activeRouteClassification()
                }

                Text("Valget huskes per hodetelefon/port. «Ren kino» bevarer TrueHD Atmos og DTS:X-høyder binauralt.")
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted)
            }

            Divider().overlay(LunaTheme.warmSpecular.opacity(0.08))

            VStack(alignment: .leading, spacing: 8) {
                Text("Lydmodus")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.linenPrimary)

                Picker("Lydmodus", selection: Bindable(session.comfort).audioEnhancement) {
                    ForEach(AudioEnhancementMode.allCases) { mode in
                        Text(mode.displayTitle).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private var playbackCard: some View {
        settingsCard(title: "Undertekst & avspilling") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Kveldslys (undertekst-demping)")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.linenPrimary)
                Picker("Kveldslys", selection: Bindable(session.comfort).hdrSubtitlePreset) {
                    ForEach(HDRSubtitlePreset.allCases) { preset in
                        Text(preset.compactPillLabel).tag(preset)
                    }
                }
                .pickerStyle(.segmented)
                Text(session.comfort.hdrSubtitlePreset.settingsDescription)
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted)
            }

            Divider().overlay(LunaTheme.warmSpecular.opacity(0.08))

            Toggle(LunaCopy.autoPlayNextEpisodeTitle, isOn: Bindable(session.comfort).autoPlayNextEpisode)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.linenPrimary)
                .tint(LunaTheme.champagneLight)

            Toggle("Smart nordisk undertekstregel", isOn: Bindable(session.comfort).smartNordicSubtitleRule)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.linenPrimary)
                .tint(LunaTheme.champagneLight)

            Toggle(isOn: Bindable(session.comfort).hideEpisodeSpoilers) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LunaCopy.hideEpisodeSpoilersTitle)
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(LunaTheme.linenPrimary)
                    Text(LunaCopy.hideEpisodeSpoilersSubtitle)
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.sandMuted)
                }
            }
            .tint(LunaTheme.champagneLight)
        }
    }

    private var offlineCard: some View {
        settingsCard(title: "Offline & nedlastinger") {
            Toggle("Tillat mobildata for nedlasting", isOn: $downloadManager.allowCellularDownloads)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.linenPrimary)
                .tint(LunaTheme.champagneLight)

            infoRow(
                "Brukt lagring",
                value: LunaByteFormatter.formatBinarySize(bytes: downloadManager.totalUsedBytes, gbDecimals: 1) ?? "0 MB"
            )
            infoRow(
                "Ledig plass",
                value: downloadManager.availableDiskSpaceBytes()
                    .flatMap { LunaByteFormatter.formatBinarySize(bytes: $0, gbDecimals: 1) } ?? "—"
            )
        }
    }

    private var connectionCard: some View {
        settingsCard(title: "Tilkobling") {
            infoRow("Enhet", value: session.core.deviceName)
            infoRow("Profil", value: "OLED · Dolby Vision · Binaural")
            infoRow("Server", value: session.serverBaseURL?.absoluteString ?? "—")
            infoRow("Versjon", value: AppSessionStore.currentAppVersionDisplayString())

            MobileSecondaryButton(title: "Koble fra LunaCore", systemImage: "rectangle.portrait.and.arrow.right", isDestructive: true) {
                showUnpairConfirm = true
            }
            .padding(.top, 4)
        }
    }

    private func infoRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.sandMuted)
            Spacer()
            Text(value)
                .font(LunaTheme.Font.caption)
                .foregroundStyle(LunaTheme.linenPrimary)
                .lineLimit(1)
        }
    }

    private func settingsCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(LunaTheme.Font.sectionSerif)
                .foregroundStyle(LunaTheme.linenPrimary)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(LunaTheme.surfacePanel)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(LunaTheme.warmSpecular.opacity(0.08), lineWidth: 0.8)
        )
    }
}
