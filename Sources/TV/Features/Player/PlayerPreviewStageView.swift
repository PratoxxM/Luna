import SwiftUI
import LunaEngine

struct PlayerPreviewBackdropView: View {
    let client: LunaCoreClient?
    let backdropPath: String?

    var body: some View {
        ZStack {
            if let backdropURL = client?.resolveArtworkURL(backdropPath, target: .backdrop) {
                CachedArtworkView(
                    url: backdropURL,
                    client: client,
                    maxPixelSize: ArtworkDecodeTargets.detailHeroMaxPixelSize,
                    placeholderSymbol: "film",
                    contentMode: .fill,
                    reuseAnyCachedSize: true,
                    retainDuringPlayback: true
                )
            }
        }
        .allowsHitTesting(false)
    }
}

/// Stands in for `SubtitleOverlayView` in previews, on the same layer and with the same placement.
struct PlayerPreviewSubtitleView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let previewTwoLineCue = "Velkommen tilbake til avdelingen.\nHele etasjen har ventet på dere i hele kveld."

    let comfort: ComfortPreferences
    let activeQuickPanel: PlayerQuickPanelTab?
    let isBottomBarShown: Bool
    let isQuickPanelOpen: Bool
    var rangeMode: SubtitleDynamicRangeMode = .dolbyVision
    var roomProfile: LunaRoomProfile = .standard
    var isNerdHUDVisible: Bool = false
    var activeSeriesOverlay: ActiveSeriesOverlayKind = .none
    var isScrubbing: Bool = false

    var body: some View {
        let placement = SubtitleOverlayLayout.verticalPlacement(
            isBottomBarVisible: isBottomBarShown,
            isQuickPanelOpen: isQuickPanelOpen,
            isNerdHUDVisible: isNerdHUDVisible,
            activeSeriesOverlay: activeSeriesOverlay,
            isScrubbing: isScrubbing,
            placementMode: comfort.subtitlePlacement
        )
        let subtitleOpacity = PlayerOSDVisibilityPolicy.liveSubtitleOpacity(activeQuickPanel: activeQuickPanel)
        VStack {
            if !placement.relocateToTop {
                Spacer()
            }
            SubtitleOverlayView.previewCueView(
                text: Self.previewTwoLineCue,
                comfort: comfort,
                rangeMode: rangeMode,
                roomProfile: roomProfile
            )
            .padding(.leading, placement.relocateToTop ? placement.leadingInset : 120)
            .padding(.trailing, placement.relocateToTop ? placement.trailingInset : 120)
            .padding(.top, placement.relocateToTop ? placement.topInset : 0)
            .padding(.bottom, placement.relocateToTop ? 0 : placement.bottomInset)
            if placement.relocateToTop {
                Spacer()
            }
        }
        .opacity(subtitleOpacity)
        .animation(
            LunaFocusStyle.calmEaseOut(
                duration: PlayerOSDVisibilityPolicy.subtitlePopoverFadeDurationSeconds,
                reduceMotion: reduceMotion
            ),
            value: subtitleOpacity
        )
        .allowsHitTesting(false)
    }
}

/// Clean collision-free Kveldslys subtitle calibration preview positioned to the right of
/// the open `Tekst` popover whenever the user actively changes `Kveldslys` percentage.
struct KveldslysSubtitlePreviewView: View {
    let comfort: ComfortPreferences
    var rangeMode: SubtitleDynamicRangeMode = .dolbyVision
    var roomProfile: LunaRoomProfile = .standard
    var triggerFrame: CGRect? = nil

    var body: some View {
        let panelLeadingX = PlayerQuickPanelView.resolvedPanelLeadingX(
            triggerFrame: triggerFrame,
            tab: .subtitles
        )
        let previewLeadingX = panelLeadingX + PlayerQuickPanelView.panelWidth(for: .subtitles) + 44

        VStack {
            Spacer(minLength: 0)

            VStack(spacing: 12) {
                Text("Kveldslys · \(comfort.hdrSubtitlePreset.shortTitle)")
                    .font(LunaTheme.Font.caption)
                    .foregroundStyle(LunaTheme.sandMuted.opacity(0.84))
                    .lineLimit(1)

                SubtitleOverlayView.previewCueView(
                    text: "Slik ser underteksten ut\ni mørke scener.",
                    comfort: comfort,
                    rangeMode: rangeMode,
                    roomProfile: roomProfile
                )
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .frame(maxWidth: .infinity)
            .lunaGlassSurface(
                cornerRadius: LunaTokens.Radius.card,
                tintColor: LunaTheme.surfacePanel,
                opaqueBaseOpacity: 0.84,
                specularOpacity: 0.03,
                borderColor: LunaTheme.modalBorderColor,
                borderWidth: 1.0,
                showsShadow: true,
                clipsContent: true
            )
            .padding(.leading, previewLeadingX)
            .padding(.trailing, LunaTheme.horizontalGutter)
            .padding(.bottom, 248)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct CoalescedSeekOverlayLeafView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let viewModel: PlayerViewModel

    var body: some View {
        if abs(viewModel.coalescedSeekDelta) >= 1 && !viewModel.isScrubbing {
            CoalescedSeekFeedbackPillView(deltaSeconds: viewModel.coalescedSeekDelta)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .scale(scale: 0.92).combined(with: .opacity)
                )
        }
    }
}
