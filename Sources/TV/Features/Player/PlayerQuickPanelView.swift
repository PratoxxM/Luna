import SwiftUI

/// Button-anchored Lampelys popover positioned directly above the triggering bottom-bar pill.
/// Supports direct Left/Right tab switching from full-width rows, starts deterministically on the
/// active (`✓`) item inside each list, and uses a lightweight `16 pt` shadow for 4K DV P7 FEL headroom.
struct PlayerQuickPanelView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let viewModel: PlayerViewModel
    let comfort: ComfortPreferences
    let tab: PlayerQuickPanelTab
    var triggerFrame: CGRect? = nil
    var canSwitchTabs: Bool = true
    var onSwitchTab: (QuickPanelHorizontalDirection) -> Void = { _ in }
    var onKveldslysChanged: () -> Void = {}
    let onClose: (_ returnFocusToPill: Bool) -> Void

    @FocusState var focusedItemID: String?
    @State private var contentHeight: CGFloat = 280
    @Namespace var panelFocusNamespace

    private static let topScrollFadeHeight: CGFloat = 20
    private static let bottomScrollFadeHeight: CGFloat = 36
    nonisolated static let maxScrollAreaHeight: CGFloat = 620
    nonisolated static let maxSubtitlesScrollAreaHeight: CGFloat = 684
    nonisolated static let maxPictureScrollAreaHeight: CGFloat = 556
    nonisolated static let nonScrollTopPadding: CGFloat = 6
    nonisolated static let nonScrollBottomPadding: CGFloat = 20
    nonisolated static let scrollTopPadding: CGFloat = 14
    nonisolated static let scrollBottomPadding: CGFloat = 44
    nonisolated static let lampelysPanelWidth: CGFloat = 960
    nonisolated static let bottomPaddingAboveProgressBar: CGFloat = 232

    nonisolated static func maxScrollAreaHeight(for tab: PlayerQuickPanelTab) -> CGFloat {
        switch tab {
        case .picture:
            return maxPictureScrollAreaHeight
        case .subtitles:
            return maxSubtitlesScrollAreaHeight
        case .audio, .source:
            return maxScrollAreaHeight
        }
    }

    private var maxScrollContentHeight: CGFloat {
        Self.maxScrollAreaHeight(for: tab)
    }

    nonisolated static func glassBaseOpacity(for tab: PlayerQuickPanelTab) -> Double {
        tab == .subtitles ? 0.92 : LunaGlassStyle.modalBaseOpacity
    }

    nonisolated static func resolvedScrollLayout(
        rawContentHeight: CGFloat,
        maxHeight: CGFloat = maxScrollAreaHeight
    ) -> (isScrollable: Bool, containerHeight: CGFloat) {
        let nonScrollHeight = rawContentHeight + nonScrollTopPadding + nonScrollBottomPadding
        if nonScrollHeight <= maxHeight {
            return (false, max(120, nonScrollHeight))
        }
        return (true, maxHeight)
    }

    nonisolated static func panelWidth(for tab: PlayerQuickPanelTab) -> CGFloat {
        Self.lampelysPanelWidth
    }

    nonisolated static func resolvedPanelLeadingX(
        triggerFrame: CGRect?,
        tab: PlayerQuickPanelTab,
        containerWidth: CGFloat = 1920,
        gutter: CGFloat = LunaTheme.horizontalGutter
    ) -> CGFloat {
        _ = triggerFrame
        return min(gutter, max(0, containerWidth - gutter - panelWidth(for: tab)))
    }

    private var panelWidth: CGFloat {
        Self.panelWidth(for: tab)
    }

    var preferredActiveItemID: String {
        switch tab {
        case .subtitles:
            if let subIdx = viewModel.activeSubtitleTrackIndex {
                return "sub-\(subIdx)"
            }
            return "sub-off"
        case .audio:
            if PreviewLaunchConfiguration.current == PreviewLaunchConfiguration(screen: .playerAudio, focusDirection: .select) {
                return "aud-sleep"
            }
            if let audIdx = viewModel.activeAudioTrackIndex {
                return "aud-\(audIdx)"
            }
            if let first = viewModel.trackController.drawerAudioOptions.first {
                return "aud-\(first.id)"
            }
            return "aud-mode-\(viewModel.audioEnhancement.rawValue)"
        case .source:
            let activeId = viewModel.activeSession?.selectedCandidate.candidateId
            if let match = viewModel.alternatives.first(where: { cand in
                activeId != nil ? (cand.candidateId == activeId) : (cand.isActive == true)
            }) {
                return "src-\(match.candidateId)"
            }
            if let first = viewModel.alternatives.first {
                return "src-\(first.candidateId)"
            }
            return "src-empty"
        case .picture:
            return "pic-upscale-\(comfort.lowResUpscaleMode.rawValue)"
        }
    }

    var body: some View {
        let leadingX = Self.resolvedPanelLeadingX(triggerFrame: triggerFrame, tab: tab)
        let maxHeight = maxScrollContentHeight
        let scrollLayout = Self.resolvedScrollLayout(rawContentHeight: contentHeight, maxHeight: maxHeight)

        VStack(alignment: .leading, spacing: 10) {
            panelHeader

            Rectangle()
                .fill(LunaTheme.rowSeparator)
                .frame(height: 1)

            ScrollViewReader { proxy in
                panelScrollView(proxy: proxy, maxHeight: maxHeight)
                    .lunaVerticalScrollFadeMask(
                        enabled: scrollLayout.isScrollable,
                        topHeight: Self.topScrollFadeHeight,
                        bottomHeight: Self.bottomScrollFadeHeight,
                        softBottomFade: true
                    )
            }
            .focusScope(panelFocusNamespace)
            .focusSection()

            if tab == .picture {
                pictureStatusFooter
            }
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 18)
        .frame(width: panelWidth, alignment: .leading)
        .lunaGlassSurface(
            cornerRadius: LunaTokens.Radius.panel,
            tintColor: LunaTheme.surfacePanel,
            opaqueBaseOpacity: Self.glassBaseOpacity(for: tab),
            specularOpacity: 0.025,
            borderColor: nil,
            borderGradient: LunaTheme.playerOverlayRimGradient,
            borderWidth: 1.0,
            showsShadow: true,
            clipsContent: true
        )
        .padding(.leading, leadingX)
        .padding(.bottom, Self.bottomPaddingAboveProgressBar)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .animation(LunaFocusStyle.spring(reduceMotion: reduceMotion), value: tab)
        .task(id: "\(tab.rawValue)#\(viewModel.activeSession?.sessionId ?? "")") {
            guard tab == .source,
                  viewModel.alternativesSessionId != viewModel.activeSession?.sessionId else {
                return
            }
            await viewModel.loadAlternatives()
        }
    }

    private func panelScrollView(proxy: ScrollViewProxy, maxHeight: CGFloat) -> some View {
        let scrollLayout = Self.resolvedScrollLayout(rawContentHeight: contentHeight, maxHeight: maxHeight)
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 4) {
                panelListContent
            }
            .onGeometryChange(for: CGFloat.self) { geo in
                geo.size.height
            } action: { newHeight in
                if newHeight > 10, abs(contentHeight - newHeight) > 1 {
                    contentHeight = newHeight
                }
            }
            .padding(.top, scrollLayout.isScrollable ? Self.scrollTopPadding : Self.nonScrollTopPadding)
            .padding(.bottom, scrollLayout.isScrollable ? Self.scrollBottomPadding : Self.nonScrollBottomPadding)
            .padding(.horizontal, 6)
        }
        .frame(height: scrollLayout.containerHeight)
        .task(id: "\(tab.rawValue)#\(tab == .source ? "\(viewModel.alternatives.count):\(viewModel.isLoadingAlternatives)" : "0")#\(viewModel.activeSession?.sessionId ?? "")") {
            let targetID = preferredActiveItemID
            proxy.scrollTo(targetID)
            focusedItemID = targetID
            for delayNs: UInt64 in [16_000_000, 48_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled else { return }
                proxy.scrollTo(targetID)
                if focusedItemID != targetID {
                    focusedItemID = targetID
                } else {
                    return
                }
            }
        }
    }

    nonisolated static func sourceHeaderResumeLabel(currentSeconds: Double) -> String? {
        guard currentSeconds.isFinite, currentSeconds >= 1.0 else {
            return nil
        }
        return "Fortsetter ved \(PlayerTimelinePolicy.formatSeconds(currentSeconds))"
    }

    private var currentPlaybackSecondsForSourceHeader: Double {
        if let override = viewModel.previewPlayheadOverrideSeconds {
            return override
        }
        let live = viewModel.transport.currentTime
        if live.isFinite, live > 0.5 {
            return live
        }
        return viewModel.activeSession?.stream.startPositionSeconds ?? 0
    }

    private var panelHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: tab.systemImage)
                .font(LunaTheme.Font.listRowIcon)
                .foregroundStyle(LunaTheme.sandMuted)
            Text(tab.panelHeaderTitle)
                .font(LunaTheme.Font.cardTitle)
                .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                .lineLimit(1)

            Spacer(minLength: 12)

            if tab == .source,
               let resumeLabel = Self.sourceHeaderResumeLabel(currentSeconds: currentPlaybackSecondsForSourceHeader) {
                Text(resumeLabel)
                    .font(LunaTheme.Font.caption.monospacedDigit())
                    .foregroundStyle(LunaTheme.sandMuted.opacity(0.76))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private var pictureStatusFooter: some View {
        VStack(alignment: .leading, spacing: 10) {
            Rectangle()
                .fill(LunaTheme.warmSpecular.opacity(0.11))
                .frame(height: 1)

            Text(viewModel.qosReporter.videoFormatSummaryLine)
                .font(LunaTheme.Font.badge.monospacedDigit())
                .foregroundStyle(LunaTheme.champagneLight.opacity(0.84))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private var panelListContent: some View {
        switch tab {
        case .subtitles:
            subtitlesList
        case .audio:
            audioList
        case .source:
            sourceList
        case .picture:
            pictureList
        }
    }
}
