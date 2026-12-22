import LunaEngine
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UIKit
import XCTest
@testable import Luna

final class PreviewRenderingAndLaunchTests: XCTestCase {
    func testLunaEnginePinnedVersionMatchesUpgrade() {
        XCTAssertEqual(LunaEngineInfo.pinnedAetherEngineVersion, "7.85.0")
        XCTAssertEqual(LunaEngineInfo.runtimeVersion, "7.85.0")
    }

    func testPreviewMockArtworkRendererGeneratesExpectedPNGDimensionsAndScrubPreview() throws {
        let heroData = PreviewMockArtworkRenderer.artworkPNG(named: "/preview-art/sand-backdrop.png")
        XCTAssertGreaterThan(heroData.count, 100)
        XCTAssertEqual(Array(heroData.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
        let heroRepeat = PreviewMockArtworkRenderer.artworkPNG(named: "/preview-art/sand-backdrop.png")
        XCTAssertEqual(heroData, heroRepeat)

        let heroSrc = try XCTUnwrap(CGImageSourceCreateWithData(heroData as CFData, nil))
        let heroImg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(heroSrc, 0, nil))
        XCTAssertEqual(heroImg.width, 1920)
        XCTAssertEqual(heroImg.height, 1080)

        let backdropData = PreviewMockArtworkRenderer.artworkPNG(named: "/preview-art/teal-backdrop.png")
        let backdropSrc = try XCTUnwrap(CGImageSourceCreateWithData(backdropData as CFData, nil))
        let backdropImg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(backdropSrc, 0, nil))
        XCTAssertEqual(backdropImg.width, 1280)
        XCTAssertEqual(backdropImg.height, 720)

        let posterData = PreviewMockArtworkRenderer.artworkPNG(named: "/preview-art/ochre-poster.png")
        let posterSrc = try XCTUnwrap(CGImageSourceCreateWithData(posterData as CFData, nil))
        let posterImg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(posterSrc, 0, nil))
        XCTAssertEqual(posterImg.width, 640)
        XCTAssertEqual(posterImg.height, 960)

        let cinemaData = PreviewMockArtworkRenderer.artworkPNG(named: "/preview-art/cinema-stage-backdrop.png")
        let cinemaSrc = try XCTUnwrap(CGImageSourceCreateWithData(cinemaData as CFData, nil))
        let cinemaImg = try XCTUnwrap(CGImageSourceCreateImageAtIndex(cinemaSrc, 0, nil))
        XCTAssertEqual(cinemaImg.width, 1920)
        XCTAssertEqual(cinemaImg.height, 1080)

        let scrubCG = try XCTUnwrap(PreviewMockURLProtocol.makeScrubPreviewImage(width: 640, height: 360))
        XCTAssertEqual(scrubCG.width, 640)
        XCTAssertEqual(scrubCG.height, 360)
    }

    @MainActor
    func testExpandedPreviewTargetsConfigureSessionAndLaunchViewsCleanly() throws {
        let nerdStore = AppSessionStore(previewConfiguration: PreviewLaunchConfiguration(screen: .playerNerdHud))
        XCTAssertTrue(nerdStore.comfort.showNerdHUD)

        let curtainReq = PreviewMockFixtures.playerLaunchRequest(for: .playerCurtain)
        XCTAssertNil(curtainReq.prepareToken)

        let engine = try LunaApp.makeSharedPlaybackEngine()
        defer {
            PlayerAudioSessionCoordinator.shared.cancelDeferredDisplayCriteriaReset()
            engine.stop(resetDisplayCriteria: true)
        }

        let searchFocusedConfig = PreviewLaunchConfiguration(screen: .search, focusDirection: .select)
        XCTAssertFalse(MainNavigationShell.shouldSeedDuneSearchQuery(for: searchFocusedConfig))
        XCTAssertEqual(MainNavigationShell.initialPreviewSearchQuery(for: searchFocusedConfig), "")

        let searchShrekConfig = PreviewLaunchConfiguration(screen: .search, focusDirection: .left)
        XCTAssertFalse(MainNavigationShell.shouldSeedDuneSearchQuery(for: searchShrekConfig))
        XCTAssertEqual(MainNavigationShell.initialPreviewSearchQuery(for: searchShrekConfig), "Shrek")

        let searchRightConfig = PreviewLaunchConfiguration(screen: .search, focusDirection: .right)
        XCTAssertEqual(MainNavigationShell.initialPreviewSearchQuery(for: searchRightConfig), "Dune")

        let searchDownConfig = PreviewLaunchConfiguration(screen: .search, focusDirection: .down)
        XCTAssertEqual(MainNavigationShell.initialPreviewSearchQuery(for: searchDownConfig), "Dune")

        let searchSeededConfig = PreviewLaunchConfiguration(screen: .search)
        XCTAssertTrue(MainNavigationShell.shouldSeedDuneSearchQuery(for: searchSeededConfig))
        XCTAssertEqual(MainNavigationShell.initialPreviewSearchQuery(for: searchSeededConfig), "Dune")

        XCTAssertNil(PreviewScreenTarget.parse("player-chapters"))
        XCTAssertEqual(MainNavigationShell.previewSettingsCategory(for: .settings), .audioAndVideo)
        XCTAssertEqual(MainNavigationShell.previewSettingsCategory(for: .settingsSubtitles), .subtitles)
        XCTAssertEqual(MainNavigationShell.previewSettingsCategory(for: PreviewScreenTarget.parse("settings-advanced")), .advanced)
        XCTAssertEqual(MainNavigationShell.previewSettingsCategory(for: PreviewScreenTarget.parse("settings-system")), .system)

        for target in PreviewScreenTarget.allCases {
            let shell = MainNavigationShell(
                playbackEngine: engine,
                previewConfiguration: PreviewLaunchConfiguration(screen: target)
            )
            XCTAssertEqual(shell.previewConfiguration?.screen, target)
        }
        let searchFocusedShell = MainNavigationShell(
            playbackEngine: engine,
            previewConfiguration: searchFocusedConfig
        )
        XCTAssertEqual(searchFocusedShell.previewConfiguration?.focusDirection, .select)

        let playerVM = PlayerViewModel(engine: engine, comfort: nerdStore.comfort, bindOnInit: false)
        defer { playerVM.cancelAllSessionTasks() }
        let playerReq = PreviewMockFixtures.playerLaunchRequest(for: .playerPicture)
        playerVM.configurePreviewPlayback(
            request: playerReq,
            session: PreviewMockFixtures.playerSession(for: .playerPicture),
            client: nil
        )
        XCTAssertFalse(ResolvingCurtainView.showsTechnicalSourcePill)
        XCTAssertEqual(SeriesNextEpisodeCardView.cardBorderColor, LunaTheme.champagneLight.opacity(0.16))
        playerVM.sessionController.startupState.resolveHeadline = "Utgave A · 4K Remux · På NVMe"
        let canvasBounds = CGSize(width: 1920, height: 1080)
        for view in [
            AnyView(ResolvingCurtainView(viewModel: playerVM, initialRequest: playerReq, client: nil)),
            AnyView(PlayerFatalErrorOverlayView(message: "Kunne ikke åpne videostrømmen.", canPickSource: true, onRetry: {}, onPickSource: {}, onDismiss: {})),
            AnyView(PlayerBottomBarView(viewModel: playerVM, fallbackRequest: playerReq)),
            AnyView(ScrubPreviewBubbleView(targetSeconds: 1200, originSeconds: 600, previewImage: nil, drawsInCompositorView: false, onMountCompositorView: { _ in })),
            AnyView(NerdHUDView(engine: engine, viewModel: playerVM)),
            AnyView(PlayerQuickPanelView(viewModel: playerVM, comfort: nerdStore.comfort, tab: .picture, onClose: { _ in })),
            AnyView(PlayerQuickPanelView(viewModel: playerVM, comfort: nerdStore.comfort, tab: .subtitles, onClose: { _ in })),
            AnyView(PlayerQuickPanelView(viewModel: playerVM, comfort: nerdStore.comfort, tab: .audio, onClose: { _ in })),
            AnyView(PlayerQuickPanelView(viewModel: playerVM, comfort: nerdStore.comfort, tab: .source, onClose: { _ in })),
        ] {
            let fit = UIHostingController(rootView: view).sizeThatFits(in: canvasBounds)
            XCTAssertGreaterThan(fit.width, 0)
            XCTAssertLessThanOrEqual(fit.height, 1080)
        }

        let onboarding = PairingOnboardingView(isPreviewMode: true)
        _ = onboarding
    }
}
