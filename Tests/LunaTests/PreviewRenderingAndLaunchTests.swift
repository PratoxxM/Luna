import AetherBridge
import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import XCTest
@testable import Luna

final class PreviewRenderingAndLaunchTests: XCTestCase {
    func testAetherBridgePinnedVersionMatchesUpgrade() {
        XCTAssertEqual(AetherBridgeInfo.pinnedAetherEngineVersion, "7.83.0")
        XCTAssertEqual(AetherEngine.version, "7.83.0")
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

        let engine = try LunaApp.makeSharedEngine()
        defer {
            PlayerAudioSessionCoordinator.shared.cancelDeferredDisplayCriteriaReset()
            engine.stop(resetDisplayCriteria: true)
        }

        let searchFocusedConfig = PreviewLaunchConfiguration(screen: .search, focusDirection: .select)
        XCTAssertFalse(MainNavigationShell.shouldSeedDuneSearchQuery(for: searchFocusedConfig))

        let searchSeededConfig = PreviewLaunchConfiguration(screen: .search)
        XCTAssertTrue(MainNavigationShell.shouldSeedDuneSearchQuery(for: searchSeededConfig))

        XCTAssertNil(PreviewScreenTarget.parse("player-chapters"))
        XCTAssertEqual(MainNavigationShell.previewSettingsCategory(for: .settings), .audioAndVideo)
        XCTAssertEqual(MainNavigationShell.previewSettingsCategory(for: .settingsSubtitles), .subtitles)
        XCTAssertEqual(MainNavigationShell.previewSettingsCategory(for: PreviewScreenTarget.parse("settings-advanced")), .advanced)
        XCTAssertEqual(MainNavigationShell.previewSettingsCategory(for: PreviewScreenTarget.parse("settings-system")), .system)

        for target in [
            PreviewScreenTarget.customRow,
            .person,
            .search,
            .settingsSubtitles,
            .settingsAudio,
            .settingsDiagnostics,
            .detailSeasons,
            .detailMore,
            .detailOverview,
            .detailDelete,
            .playerCurtain,
            .playerNerdHud,
            .playerOsd,
            .playerSubtitles,
            .playerAudio,
            .playerSource,
            .playerPicture,
        ] {
            let shell = MainNavigationShell(
                engine: engine,
                previewConfiguration: PreviewLaunchConfiguration(screen: target)
            )
            XCTAssertEqual(shell.previewConfiguration?.screen, target)
        }

        let onboarding = PairingOnboardingView(isPreviewMode: true)
        _ = onboarding
    }
}
