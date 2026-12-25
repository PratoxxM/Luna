import SwiftUI
import CoreGraphics
import LunaEngine

enum PlayerBottomBarAction: Hashable {
    case panel(PlayerQuickPanelTab)
    case nextEpisode
}

struct QuickActionAnchorFramesKey: PreferenceKey {
    static let defaultValue: [PlayerQuickPanelTab: CGRect] = [:]

    static func reduce(
        value: inout [PlayerQuickPanelTab: CGRect],
        nextValue: () -> [PlayerQuickPanelTab: CGRect]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Shade behind the bottom bar. A separate layer below `SubtitleOverlayView`: subtitles are lifted
/// above the bar but still sit inside the shade, so drawing it on top would dim them.
struct PlayerBottomShadeView: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: LunaTheme.pureBlack.opacity(0.00), location: 0.00),
                .init(color: LunaTheme.pureBlack.opacity(0.05), location: 0.11),
                .init(color: LunaTheme.pureBlack.opacity(0.22), location: 0.23),
                .init(color: LunaTheme.pureBlack.opacity(0.45), location: 0.31),
                .init(color: LunaTheme.pureBlack.opacity(0.66), location: 0.39),
                .init(color: LunaTheme.pureBlack.opacity(0.77), location: 0.49),
                .init(color: LunaTheme.pureBlack.opacity(0.84), location: 0.60),
                .init(color: LunaTheme.pureBlack.opacity(0.88), location: 0.71),
                .init(color: LunaTheme.pureBlack.opacity(0.93), location: 0.83),
                .init(color: LunaTheme.pureBlack.opacity(0.98), location: 1.00),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(height: 700)
        // Pin to the bottom of the full screen; a fixed-height view alone is centred in the
        // expanded region and leaves a strip of undimmed picture below it.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Evening-cinema transport OSD with bottom quick-action strip (`Tekst · Lyd · Utgave · Bilde`).
/// Leaf timeline & clock observers remain isolated so 10 Hz engine ticks and 60 Hz scrub updates
/// never re-render `PlayerBottomBarView` or `PlayerContainerView`.
struct PlayerBottomBarView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let viewModel: PlayerViewModel
    let fallbackRequest: PlaybackLaunchRequest
    var activeQuickPanel: PlayerQuickPanelTab? = nil
    var isQuickActionsModeActive: Bool = false
    var suppressFloatingNextPill: Bool = false
    var focusRequestNonce: Int = 0
    var clearFocusNonce: Int = 0
    var requestedAction: PlayerBottomBarAction = .panel(.subtitles)
    var onOpenQuickPanel: (PlayerQuickPanelTab) -> Void = { _ in }
    var onPlayNextEpisode: (TvNextEpisodeSummary) -> Void = { _ in }
    var onFocusPresenceChanged: (Bool) -> Void = { _ in }
    var onUserNavigatedOSD: () -> Void = {}
    var onReturnFocusToCanvas: () -> Void = {}

    @FocusState private var focusedAction: PlayerBottomBarAction?
    @State private var activeFocusNonce: Int = 0
    @Namespace private var bottomBarFocusNamespace

    private var isPaused: Bool {
        viewModel.playbackPhase == .paused
    }

    private var titleDisplay: (seriesLine: String?, titleLine: String) {
        EpisodeTitleFormatter.bottomBarLabels(
            sessionItem: viewModel.activeSession?.item,
            request: viewModel.currentRequest ?? fallbackRequest
        )
    }

    nonisolated static func shouldHideHeaderForOverlay(
        isScrubbing: Bool,
        activeQuickPanel: PlayerQuickPanelTab?
    ) -> Bool {
        isScrubbing || activeQuickPanel != nil
    }

    nonisolated static func shouldShowEndsAtLabel(activeQuickPanel: PlayerQuickPanelTab?) -> Bool {
        activeQuickPanel == nil
    }

    nonisolated static func shouldSuppressFloatingNextPill(
        activeSeriesOverlay: ActiveSeriesOverlayKind
    ) -> Bool {
        activeSeriesOverlay == .nextEpisodeCard
    }

    nonisolated static func showsActiveIndicatorDot(
        for tab: PlayerQuickPanelTab,
        isOpenPopover: Bool,
        hasActiveSubtitle: Bool,
        hasCustomAudioAdjustment: Bool
    ) -> Bool {
        _ = isOpenPopover
        switch tab {
        case .subtitles:
            return hasActiveSubtitle
        case .audio:
            return hasCustomAudioAdjustment
        case .source, .picture:
            return false
        }
    }

    var body: some View {
        let duration = viewModel.effectiveDurationSeconds
        let titles = titleDisplay
        let hideHeaderForOverlay = Self.shouldHideHeaderForOverlay(
            isScrubbing: viewModel.isScrubbing,
            activeQuickPanel: activeQuickPanel
        )
        let formatBadges = viewModel.qosReporter.hudFormatBadges

        ZStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .lastTextBaseline, spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let seriesLine = titles.seriesLine {
                            Text(seriesLine)
                                .accessibilityLabel(EpisodeTitleFormatter.spoken(seriesLine))
                                .font(LunaTheme.Font.caption)
                                .foregroundStyle(LunaTheme.sandMuted.opacity(0.84))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }

                        HStack(alignment: .center, spacing: 12) {
                            Text(titles.titleLine)
                                .accessibilityLabel(EpisodeTitleFormatter.spoken(titles.titleLine))
                                .font(LunaTheme.Font.titleSerif)
                                .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            ForEach(formatBadges, id: \.self) { badge in
                                LunaSmokedBadge(
                                    text: badge,
                                    textColor: LunaTheme.sandMuted,
                                    cornerRadius: LunaTheme.cinemaTagRadius,
                                    baseOpacity: 0.92,
                                    horizontalPadding: 10,
                                    verticalPadding: 4,
                                    tracking: LunaTheme.techBadgeTracking
                                )
                                .fixedSize(horizontal: true, vertical: false)
                                .layoutPriority(1)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(hideHeaderForOverlay ? 0 : 1)
                    .allowsHitTesting(false)

                    EndsAtLeafView(
                        viewModel: viewModel,
                        scrubState: viewModel.scrubState,
                        engine: viewModel.engine,
                        duration: duration
                    )
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
                    .opacity(Self.shouldShowEndsAtLabel(activeQuickPanel: activeQuickPanel) ? (viewModel.isScrubbing ? 0.80 : 1.0) : 0)
                    .allowsHitTesting(false)
                }
                .animation(LunaFocusStyle.calmEaseOut(duration: 0.14, reduceMotion: reduceMotion), value: hideHeaderForOverlay)

                TimelineScrubberLeafView(
                    viewModel: viewModel,
                    scrubState: viewModel.scrubState,
                    engine: viewModel.engine,
                    duration: duration,
                    isPaused: isPaused,
                    isTimelineFocused: viewModel.isScrubbing || (!isQuickActionsModeActive && activeQuickPanel == nil && focusedAction == nil),
                    showPausedSwipeHint: isPaused && !isQuickActionsModeActive && activeQuickPanel == nil
                )
                .allowsHitTesting(false)

                quickActionsRow
                    .padding(.top, 4)
            }
            .padding(.horizontal, LunaTheme.horizontalGutter)
            .padding(.top, 96)
            .padding(.bottom, LunaTokens.Layout.safeBottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .onAppear {
            if isQuickActionsModeActive && focusRequestNonce > 0 && activeQuickPanel == nil {
                activeFocusNonce = focusRequestNonce
            } else {
                activeFocusNonce = 0
                focusedAction = nil
            }
        }
        .onChange(of: focusRequestNonce) { _, newNonce in
            guard isQuickActionsModeActive && activeQuickPanel == nil else { return }
            activeFocusNonce = newNonce
        }
        .onChange(of: isQuickActionsModeActive) { _, active in
            if !active {
                activeFocusNonce = 0
                focusedAction = nil
            }
        }
        .onChange(of: clearFocusNonce) { _, _ in
            activeFocusNonce = 0
            focusedAction = nil
        }
        .lunaEntryFocusTarget(
            nonce: activeFocusNonce,
            isActive: isQuickActionsModeActive && activeQuickPanel == nil,
            focus: $focusedAction,
            target: { requestedAction }
        )
        .onChange(of: focusedAction) { _, newValue in
            onFocusPresenceChanged(newValue != nil)
            if newValue != nil {
                onUserNavigatedOSD()
            }
        }
        .onDisappear {
            activeFocusNonce = 0
            onFocusPresenceChanged(false)
        }
    }

    @ViewBuilder
    private var quickActionsRow: some View {
        let tabs = PlayerQuickPanelTab.visibleTabs
        let interactive = (isQuickActionsModeActive && activeQuickPanel == nil && !viewModel.isScrubbing)
        HStack(spacing: 12) {
            ForEach(tabs) { tab in
                let isOpenPopover = (activeQuickPanel == tab)
                let showsActiveDot = Self.showsActiveIndicatorDot(
                    for: tab,
                    isOpenPopover: isOpenPopover,
                    hasActiveSubtitle: viewModel.activeSubtitleTrackIndex != nil,
                    hasCustomAudioAdjustment: viewModel.audioEnhancement != .reference || viewModel.audioDelayMs != 0
                )
                LunaPillButton(
                    tab.title,
                    systemImage: tab.systemImage,
                    showsTrailingDot: showsActiveDot,
                    isSelected: isOpenPopover,
                    emphasizedSelection: true,
                    prominence: .glassPill,
                    size: .compact,
                    hdrSafe: true
                ) {
                    onOpenQuickPanel(tab)
                }
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: QuickActionAnchorFramesKey.self,
                            value: [tab: geo.frame(in: .named("playerOSD"))]
                        )
                    }
                )
                .focused($focusedAction, equals: .panel(tab))
                .prefersDefaultFocus(requestedAction == .panel(tab), in: bottomBarFocusNamespace)
            }

            Spacer(minLength: 16)

            if !suppressFloatingNextPill, let next = viewModel.activeSession?.nextEpisode {
                LunaPillButton(
                    "Neste episode",
                    systemImage: "forward.end.fill",
                    badgeText: EpisodeTitleFormatter.displayCode(season: next.season, episode: next.episode),
                    prominence: .glassPill,
                    size: .compact,
                    hdrSafe: true
                ) {
                    onPlayNextEpisode(next)
                }
                .focused($focusedAction, equals: .nextEpisode)
            }
        }
        .focusScope(bottomBarFocusNamespace)
        .focusSection()
        .allowsHitTesting(interactive)
        .disabled(!interactive)
        .onMoveCommand { direction in
            if direction == .up {
                activeFocusNonce = 0
                focusedAction = nil
                onReturnFocusToCanvas()
            }
        }
    }
}

// MARK: - Isolated & Bucketed Clock Leaf Views

private struct EndsAtLeafView: View {
    let viewModel: PlayerViewModel
    let scrubState: PlayerScrubState
    let engine: LunaPlaybackEngine
    let duration: Double

    @State private var bucketedCurrentSeconds: Double = 0
    @State private var lastFinishBucket: Int = -1

    private var nonScrubOverrideSeconds: Double? {
        viewModel.coalescedSeekPreviewTarget ?? viewModel.previewPlayheadOverrideSeconds
    }

    var body: some View {
        let isScrubbing = viewModel.isScrubbing
        let scrubFinishSeconds = isScrubbing ? scrubState.bucketedFinishSeconds : 0

        TimelineView(.periodic(from: .now, by: 30)) { context in
            let currentSeconds = isScrubbing
                ? scrubFinishSeconds
                : (nonScrubOverrideSeconds ?? (lastFinishBucket >= 0 ? bucketedCurrentSeconds : max(0, engine.currentTime)))
            let displayedEndsAtText = PlayerTimelinePolicy.formatFinishTimeText(
                currentSeconds: currentSeconds,
                durationSeconds: duration,
                now: context.date
            )

            Group {
                if let displayedEndsAtText, !displayedEndsAtText.isEmpty {
                    Text(displayedEndsAtText)
                        .font(LunaTheme.Font.caption.monospacedDigit())
                        .foregroundStyle(LunaTheme.sandMuted.opacity(0.84))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    Color.clear
                        .frame(width: 1, height: 1)
                }
            }
        }
        .onAppear {
            let initial = viewModel.isScrubbing
                ? scrubState.bucketedFinishSeconds
                : (nonScrubOverrideSeconds ?? max(0, engine.currentTime))
            bucketedCurrentSeconds = initial
            lastFinishBucket = PlayerTimelinePolicy.finishTimeBucket(initial)
        }
        .onChange(of: viewModel.isScrubbing) { _, scrubbing in
            let settled = scrubbing
                ? scrubState.bucketedFinishSeconds
                : (nonScrubOverrideSeconds ?? scrubState.bucketedFinishSeconds)
            bucketedCurrentSeconds = settled
            lastFinishBucket = PlayerTimelinePolicy.finishTimeBucket(settled)
        }
        .onChange(of: nonScrubOverrideSeconds) { _, nextOverride in
            guard !viewModel.isScrubbing else { return }
            let target = nextOverride ?? max(0, engine.currentTime)
            bucketedCurrentSeconds = target
            lastFinishBucket = PlayerTimelinePolicy.finishTimeBucket(target)
        }
        .onReceive(engine.clock.currentTimePublisher) { t in
            guard !viewModel.isScrubbing, nonScrubOverrideSeconds == nil else { return }
            let bucket = PlayerTimelinePolicy.finishTimeBucket(t)
            guard bucket != lastFinishBucket else { return }
            lastFinishBucket = bucket
            bucketedCurrentSeconds = t
        }
    }
}
