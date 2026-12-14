import SwiftUI
import AetherBridge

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
    let onClose: (_ returnFocusToPill: Bool) -> Void

    @FocusState var focusedItemID: String?
    @State private var contentHeight: CGFloat = 280
    @Namespace var panelFocusNamespace

    private static let topScrollFadeHeight: CGFloat = 20
    private static let bottomScrollFadeHeight: CGFloat = 36
    nonisolated static let maxScrollAreaHeight: CGFloat = 560
    nonisolated static let lampelysPanelWidth: CGFloat = 960

    private var maxScrollContentHeight: CGFloat {
        Self.maxScrollAreaHeight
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
        let width = panelWidth(for: tab)
        let rawMinX: CGFloat = {
            if let frame = triggerFrame, frame.width > 1 {
                return frame.minX
            }
            return CGFloat(tab.fallbackTriggerMinX)
        }()
        return min(max(gutter, rawMinX), max(gutter, containerWidth - gutter - width))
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
        let isScrollable = contentHeight > maxHeight + 2

        VStack(alignment: .leading, spacing: 10) {
            panelHeader

            Rectangle()
                .fill(LunaTokens.Edge.divider)
                .frame(height: LunaTokens.Layout.hairlineWidth)

            ScrollViewReader { proxy in
                panelScrollView(proxy: proxy, maxHeight: maxHeight)
                    .optionalTopBottomScrollMask(
                        enabled: isScrollable,
                        topHeight: Self.topScrollFadeHeight,
                        bottomHeight: Self.bottomScrollFadeHeight
                    )
            }
            .focusScope(panelFocusNamespace)
            .focusSection()
        }
        .padding(.horizontal, 26)
        .padding(.vertical, 18)
        .frame(width: panelWidth, alignment: .leading)
        .lunaCinemaGlassSurface(
            shadowColor: LunaTheme.pureBlack.opacity(0.58),
            shadowRadius: 16,
            shadowY: 8
        )
        .padding(.leading, leadingX)
        .padding(.bottom, 294)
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
        let isScrollable = contentHeight > maxHeight + 2
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 4) {
                panelListContent
            }
            .onGeometryChange(for: CGFloat.self) { geo in
                geo.size.height + 18
            } action: { newHeight in
                if newHeight > 10, abs(contentHeight - newHeight) > 1 {
                    contentHeight = newHeight
                }
            }
            .padding(.top, isScrollable ? 14 : 6)
            .padding(.bottom, isScrollable ? 44 : 12)
            .padding(.horizontal, 6)
        }
        .frame(height: min(max(contentHeight, 120), maxHeight))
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

    private var panelHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: tab.systemImage)
                .font(LunaTheme.Font.listRowIcon)
                .foregroundStyle(LunaTheme.moonlight)
            Text(tab.panelHeaderTitle)
                .font(LunaTheme.Font.cardTitle)
                .foregroundStyle(LunaTheme.linen)
                .lineLimit(1)
        }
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

private extension View {
    @ViewBuilder
    func optionalTopBottomScrollMask(
        enabled: Bool,
        topHeight: CGFloat,
        bottomHeight: CGFloat
    ) -> some View {
        if enabled {
            self.mask {
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [.clear, LunaTheme.pureBlack],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: topHeight)

                    LunaTheme.pureBlack

                    LinearGradient(
                        stops: [
                            .init(color: LunaTheme.pureBlack, location: 0.0),
                            .init(color: LunaTheme.pureBlack.opacity(0.38), location: 0.55),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: bottomHeight)
                }
            }
        } else {
            self
        }
    }
}
