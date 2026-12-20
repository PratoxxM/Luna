import SwiftUI
import LunaEngine

struct MobilePlayerView: View {
    let request: PlaybackLaunchRequest
    let session: AppSessionStore
    let engine: LunaPlaybackEngine
    let onDismiss: () -> Void

    @State private var viewModel: PlayerViewModel
    @State private var isOSDVisible: Bool = true
    @State private var showTrackSheet: Bool = false
    @State private var hideOSDTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase

    init(
        request: PlaybackLaunchRequest,
        session: AppSessionStore,
        engine: LunaPlaybackEngine,
        onDismiss: @escaping () -> Void
    ) {
        self.request = request
        self.session = session
        self.engine = engine
        self.onDismiss = onDismiss
        _viewModel = State(initialValue: PlayerViewModel(engine: engine, comfort: session.comfort))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LunaTheme.oledBlack.ignoresSafeArea()

                LunaPlayerSurface(engine: engine)
                    .ignoresSafeArea()

                SubtitleOverlayView(
                    engine: engine,
                    comfort: session.comfort,
                    roomProfile: .standard,
                    fontRegistry: viewModel.sessionController.embeddedFontRegistry,
                    subtitleDelaySeconds: viewModel.subtitleDelaySeconds,
                    seekGeneration: viewModel.seekGeneration,
                    activeSeekTargetSeconds: viewModel.activeSeekTargetSeconds,
                    isBottomBarVisible: isOSDVisible,
                    isQuickPanelOpen: showTrackSheet
                )
                .allowsHitTesting(false)

                gestureLayer(width: geo.size.width)

                if viewModel.isResolving || viewModel.isSwitchingSource {
                    MobileLoadingView(message: viewModel.isSwitchingSource ? "Bytter kilde…" : "Klargjør strøm…")
                        .background(LunaTheme.oledBlack.opacity(0.65))
                } else if let fatal = viewModel.fatalError {
                    MobileStateView(
                        title: "Kunne ikke spille av",
                        message: fatal,
                        systemImage: "exclamationmark.triangle",
                        retryTitle: "Lukk"
                    ) {
                        closePlayer()
                    }
                    .background(LunaTheme.oledBlack.opacity(0.9))
                }

                if isOSDVisible && viewModel.fatalError == nil {
                    MobilePlayerControlsOverlay(
                        engine: engine,
                        viewModel: viewModel,
                        title: activeTitle,
                        subtitle: activeSubtitle,
                        onClose: closePlayer,
                        onTogglePlayPause: {
                            viewModel.togglePlayPause()
                            scheduleAutoHide()
                        },
                        onSkipBackward: {
                            viewModel.coalesceRelativeSeek(delta: -session.comfort.skipStep.stepSeconds)
                            scheduleAutoHide()
                        },
                        onSkipForward: {
                            viewModel.coalesceRelativeSeek(delta: session.comfort.skipStep.stepSeconds)
                            scheduleAutoHide()
                        },
                        onOpenTracks: {
                            hideOSDTask?.cancel()
                            showTrackSheet = true
                            Task { await viewModel.loadAlternatives() }
                        }
                    )
                    .transition(.opacity)
                }

                if let banner = viewModel.qosReporter.transientBannerMessage ?? viewModel.remoteCommandToastMessage {
                    VStack {
                        Text(banner)
                            .font(LunaTheme.Font.caption)
                            .foregroundStyle(LunaTheme.linenPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(LunaTheme.surfacePanel.opacity(0.92)))
                            .overlay(Capsule().strokeBorder(LunaTheme.champagneLight.opacity(0.35), lineWidth: 0.8))
                            .padding(.top, 56)
                        Spacer()
                    }
                    .allowsHitTesting(false)
                }
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $showTrackSheet, onDismiss: { scheduleAutoHide() }) {
            MobilePlayerTrackSheet(viewModel: viewModel, comfort: session.comfort)
                .presentationDetents([.medium, .large])
                .presentationBackground(LunaTheme.surfacePanel)
        }
        .onAppear {
            viewModel.updateInitialScenePhase(scenePhase)
            viewModel.onUnauthorized = { session.unpairDevice() }
            viewModel.onServerUnreachable = {
                _ = await session.probeAndFailoverServerURLIfNeeded()
                return session.makeClient()
            }
            viewModel.start(request: request, client: session.makeClient())
            scheduleAutoHide()
        }
        .onChange(of: scenePhase) { _, next in
            viewModel.handleScenePhaseChange(next)
        }
        .onDisappear {
            hideOSDTask?.cancel()
        }
    }

    private func gestureLayer(width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    viewModel.coalesceRelativeSeek(delta: -session.comfort.skipStep.stepSeconds)
                    showOSDTemporarily()
                }
                .onTapGesture(count: 1) { toggleOSD() }
                .frame(width: width * 0.35)

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 1) { toggleOSD() }
                .frame(width: width * 0.30)

            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) {
                    viewModel.coalesceRelativeSeek(delta: session.comfort.skipStep.stepSeconds)
                    showOSDTemporarily()
                }
                .onTapGesture(count: 1) { toggleOSD() }
                .frame(width: width * 0.35)
        }
        .ignoresSafeArea()
    }

    private var activeTitle: String {
        viewModel.activeSession?.item.seriesTitle ?? viewModel.activeSession?.item.title ?? request.seriesTitle ?? request.title
    }

    private var activeSubtitle: String? {
        if let s = viewModel.activeSession?.item.season ?? request.season,
           let e = viewModel.activeSession?.item.episode ?? request.episode {
            let epTitle = viewModel.activeSession?.item.title ?? request.title
            return epTitle.isEmpty ? String(format: "S%02dE%02d", s, e) : String(format: "S%02dE%02d · %@", s, e, epTitle)
        }
        return nil
    }

    private func toggleOSD() {
        withAnimation(.easeOut(duration: 0.2)) {
            isOSDVisible.toggle()
        }
        if isOSDVisible { scheduleAutoHide() } else { hideOSDTask?.cancel() }
    }

    private func showOSDTemporarily() {
        withAnimation(.easeOut(duration: 0.2)) { isOSDVisible = true }
        scheduleAutoHide()
    }

    private func scheduleAutoHide() {
        hideOSDTask?.cancel()
        hideOSDTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled, !showTrackSheet, viewModel.playbackPhase == .playing else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                isOSDVisible = false
            }
        }
    }

    private func closePlayer() {
        hideOSDTask?.cancel()
        viewModel.teardownAndStop(forceResetDisplayCriteria: true, onComplete: {
            onDismiss()
        })
    }
}
