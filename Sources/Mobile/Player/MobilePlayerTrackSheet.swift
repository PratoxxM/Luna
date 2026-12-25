import SwiftUI
import LunaEngine

struct MobilePlayerTrackSheet: View {
    let viewModel: PlayerViewModel
    @Bindable var comfort: ComfortPreferences
    @Binding var isAspectFill: Bool
    @Binding var isLandscapeLocked: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    displaySection
                    bedroomAndDiagnosticsSection
                    spatialAudioSection
                    audioTracksSection
                    subtitleSection
                    sourceSection
                }
                .padding(16)
                .padding(.bottom, 28)
            }
            .background(LunaTheme.surfacePanel)
            .navigationTitle("Lyd, tekst & kilde")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ferdig") { dismiss() }
                        .foregroundStyle(LunaTheme.champagneLight)
                }
            }
        }
    }

    private var displaySection: some View {
        sectionCard("Visning") {
            Toggle(isOn: $isAspectFill) {
                Text("Fyll skjermen")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.linenPrimary)
            }
            .tint(LunaTheme.champagneLight)
            Toggle(isOn: $isLandscapeLocked) {
                Text("Lås til liggende")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.linenPrimary)
            }
            .tint(LunaTheme.champagneLight)
        }
    }

    private var bedroomAndDiagnosticsSection: some View {
        sectionCard("Soverom & diagnose") {
            MobileSleepTimerSection(controller: viewModel.sleepTimer)
            Divider().overlay(LunaTheme.warmSpecular.opacity(0.08))
            Toggle(isOn: $comfort.showNerdHUD) {
                Text("Teknisk oversikt (NerdHUD)")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.linenPrimary)
            }
            .tint(LunaTheme.champagneLight)
        }
    }

    private var spatialAudioSection: some View {
        let tc = viewModel.trackController
        return sectionCard("Sonos Ace & Romlyd") {
            MobileAudioRouteBadge(classification: tc.audioRouteClassification)
            HStack {
                Text(tc.audioRouteClassification.routeSummaryLabel)
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted)
                Spacer()
                MobileAudioRouteBadge(classification: tc.audioRouteClassification)
            }

            Picker("Romlyd", selection: Binding(
                get: { tc.audioBinauralOverride },
                set: { tc.setBinauralOverrideForActiveOutput($0) }
            )) {
                ForEach(AudioBinauralOverrideMode.allCases) { mode in
                    Text(mode.displayTitle).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Text("Valget huskes per hodetelefon/port. «Ren kino» bevarer TrueHD Atmos og DTS:X-høyder binauralt.")
                .font(LunaTheme.Font.caption)
                .foregroundStyle(LunaTheme.sandMuted)

            Picker("Lydmodus", selection: Binding(
                get: { tc.audioEnhancement },
                set: { tc.setAudioEnhancement($0) }
            )) {
                ForEach(AudioEnhancementMode.allCases) { mode in
                    Text(mode.displayTitle).tag(mode)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    private var audioTracksSection: some View {
        let tc = viewModel.trackController
        return sectionCard("Lydspor") {
            if tc.audioTracks.isEmpty {
                Text("Ingen ekstra lydspor rapportert.")
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted)
            } else {
                ForEach(tc.audioTracks, id: \.id) { track in
                    selectableRow(
                        title: track.name.isEmpty ? track.codec : track.name,
                        subtitle: [track.language, track.channelLayout].compactMap { $0 }.joined(separator: " · "),
                        selected: tc.activeAudioTrackIndex == track.id
                    ) {
                        tc.selectAudioTrack(track.id)
                    }
                }
            }
        }
    }

    private var subtitleSection: some View {
        let tc = viewModel.trackController
        return sectionCard("Undertekst & Kveldslys") {
            selectableRow(
                title: "Av",
                subtitle: nil,
                selected: tc.activeSubtitleTrackIndex == nil
            ) {
                tc.clearSubtitleManually()
            }

            ForEach(tc.subtitleTracks, id: \.id) { track in
                selectableRow(
                    title: track.name.isEmpty ? (track.language ?? "Undertekst \(track.id)") : track.name,
                    subtitle: track.isForced ? "Tvunget" : (track.isHearingImpaired ? "Hørselshemmede" : track.language),
                    selected: tc.activeSubtitleTrackIndex == track.id
                ) {
                    tc.selectSubtitleManually(track.id)
                }
            }

            Divider().overlay(LunaTheme.warmSpecular.opacity(0.08))

            Picker("Kveldslys", selection: $comfort.hdrSubtitlePreset) {
                ForEach(HDRSubtitlePreset.allCases) { preset in
                    Text(preset.displayTitle).tag(preset)
                }
            }
            .pickerStyle(.segmented)

            HStack {
                Text("Synk: \(PlaybackSyncTimingPolicy.formatSignedDelayMs(tc.subtitleDelayMs))")
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted)
                Spacer()
                MobileFilterPill(title: "−100 ms", isSelected: false) {
                    tc.adjustSubtitleDelay(byMs: -100)
                }
                MobileFilterPill(title: "0", isSelected: tc.subtitleDelayMs == 0) {
                    tc.resetSubtitleDelay()
                }
                MobileFilterPill(title: "+100 ms", isSelected: false) {
                    tc.adjustSubtitleDelay(byMs: 100)
                }
            }
        }
    }

    private var sourceSection: some View {
        sectionCard(MobileOfflinePlaybackAdapter.isOfflineSession(viewModel.activeSession) ? "Lokal fil" : "Utgave") {
            if MobileOfflinePlaybackAdapter.isOfflineSession(viewModel.activeSession),
               let active = viewModel.activeSession?.selectedCandidate {
                VStack(alignment: .leading, spacing: 4) {
                    Text(active.displayHeadline)
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(LunaTheme.champagneLight)
                    Text(active.releaseTitle)
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.sandMuted)
                        .lineLimit(2)
                }
            } else if viewModel.isLoadingAlternatives && viewModel.alternatives.isEmpty {
                ProgressView().tint(LunaTheme.champagneLight)
            } else if viewModel.alternatives.isEmpty {
                Text("Ingen andre utgaver tilgjengelig.")
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted)
            } else {
                ForEach(viewModel.alternatives, id: \.candidateId) { cand in
                    selectableRow(
                        title: cand.displayHeadline,
                        subtitle: [viewModel.failedCandidateIds.contains(cand.candidateId) ? LunaCopy.sourceJustFailed : nil, cand.resolution, cand.videoRangeType, cand.audioCodec, cand.sizeBytes.flatMap { LunaByteFormatter.formatBinarySize(bytes: $0, gbDecimals: 1) }].compactMap { $0 }.joined(separator: " · "),
                        selected: cand.candidateId == viewModel.activeSession?.selectedCandidate.candidateId
                    ) {
                        viewModel.triggerSourceSwitch(to: cand.candidateId)
                        dismiss()
                    }
                }
            }
        }
    }

    private func sectionCard<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(LunaTheme.Font.sectionTitle)
                .foregroundStyle(LunaTheme.linenPrimary)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LunaTheme.surfaceCard)
        )
    }

    private func selectableRow(
        title: String,
        subtitle: String?,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(selected ? LunaTheme.champagneLight : LunaTheme.linenPrimary)
                        .lineLimit(1)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(LunaTheme.Font.caption)
                            .foregroundStyle(LunaTheme.sandMuted)
                            .lineLimit(1)
                    }
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(LunaTheme.Font.pillIcon)
                        .foregroundStyle(LunaTheme.champagneLight)
                }
            }
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }
}
