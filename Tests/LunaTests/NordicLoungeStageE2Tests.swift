import CoreGraphics
import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import Luna

final class NordicLoungeStageE2Tests: XCTestCase {
    @MainActor
    func testSearchKindFilterVisibilityHeaderClearMonogramsAndDictationHint() throws {
        XCTAssertFalse(SearchView.shouldShowKindFilterRow(trimmedQuery: ""))
        XCTAssertTrue(SearchView.shouldShowKindFilterRow(trimmedQuery: "Eksempel"))
        XCTAssertEqual(SearchView.clearRecentHistoryIconName, "xmark.circle")
        XCTAssertTrue(SearchView.clearRecentHistoryInHeader)
        XCTAssertLessThan(ObsidianSearchContainerViewController.resultsTopInsetAdjustment, 0)
        XCTAssertLessThan(SearchView.activeSearchSectionSpacing, SearchView.idleSearchSectionSpacing)

        XCTAssertEqual(PersonPillButton.monogramInitials(for: "Timothée Chalamet"), "TC")
        XCTAssertEqual(PersonPillButton.monogramInitials(for: "Zendaya"), "Z")
        XCTAssertEqual(PersonPillButton.monogramInitials(for: "Rebecca Ferguson"), "RF")
        XCTAssertEqual(PersonPillButton.monogramInitials(for: "   "), "?")
        XCTAssertFalse(PersonPillButton.hasRealPortraitURL(nil))
        XCTAssertFalse(PersonPillButton.hasRealPortraitURL(""))
        XCTAssertFalse(PersonPillButton.hasRealPortraitURL("/preview-art/sand-poster.png"))
        XCTAssertTrue(PersonPillButton.hasRealPortraitURL("/preview-art/person-portrait.png"))
        XCTAssertTrue(PersonPillButton.hasRealPortraitURL("/img/profile.jpg"))

        XCTAssertTrue(NativeTVSearchDictationHintLayer.shouldShowDictationHint(isFieldFocused: true, queryText: "", fieldWidth: 1140))
        XCTAssertFalse(NativeTVSearchDictationHintLayer.shouldShowDictationHint(isFieldFocused: false, queryText: "", fieldWidth: 1140))
        XCTAssertFalse(NativeTVSearchDictationHintLayer.shouldShowDictationHint(isFieldFocused: true, queryText: "Dune", fieldWidth: 1140))
        XCTAssertFalse(NativeTVSearchDictationHintLayer.shouldShowDictationHint(isFieldFocused: true, queryText: "", fieldWidth: 500))

        let rawFrame = CGRect(x: 0, y: 0, width: 1140, height: 68)
        let field = UITextField(frame: rawFrame)
        let leftView = UIImageView(frame: CGRect(x: 0, y: 0, width: 30, height: 30))
        field.leftView = leftView
        let subviewCountBefore = field.subviews.count
        NativeTVSearchDictationHintLayer.update(on: field, isFieldFocused: true)
        XCTAssertEqual(field.frame, rawFrame)
        XCTAssertTrue(field.leftView === leftView)
        XCTAssertEqual(field.subviews.count, subviewCountBefore)
        let hintLayer = try XCTUnwrap(field.layer.sublayers?.first(where: { $0.name == NativeTVSearchDictationHintLayer.layerName }))
        XCTAssertFalse(hintLayer.isHidden)

        field.text = "Test"
        NativeTVSearchDictationHintLayer.update(on: field, isFieldFocused: true)
        XCTAssertTrue(hintLayer.isHidden)
        XCTAssertEqual(field.frame, rawFrame)
        XCTAssertTrue(field.leftView === leftView)
    }

    @MainActor
    func testSettingsToggleWellsTwoTierSidebarFocusSubtitlePreviewAndStorage() throws {
        XCTAssertTrue(LunaListRow.usesRecessedToggleWell)
        XCTAssertTrue(LunaSelectableRow.usesRecessedToggleWell)
        XCTAssertTrue(SettingsToggleRowButton.usesRecessedToggleWell)

        XCTAssertEqual(SettingsView.sidebarRowVisualState(isFocused: true, isSelected: true), .focused)
        XCTAssertEqual(SettingsView.sidebarRowVisualState(isFocused: false, isSelected: true), .selectedResting)
        XCTAssertEqual(SettingsView.sidebarRowVisualState(isFocused: false, isSelected: false), .unselected)
        XCTAssertTrue(SettingsView.sidebarRowUsesSpecularRim(isFocused: true, isSelected: true))
        XCTAssertFalse(SettingsView.sidebarRowUsesSpecularRim(isFocused: false, isSelected: true))
        XCTAssertFalse(SettingsView.sidebarRowUsesSpecularRim(isFocused: false, isSelected: false))

        XCTAssertEqual(SettingsAdvancedSectionView.audioSyncTitle, "Fast lydsynk (HDMI / eARC)")
        XCTAssertTrue(SettingsAdvancedSectionView.usesInlineAudioSyncStepper)

        let sdrAuto = SettingsAudioVideoSectionView.roomProfileNaturalSubtitle(
            lockMode: .auto,
            supportsDolbyVision: false,
            supportsHDR10: false,
            supportsHLG: false,
            activeRoomName: "Stua",
            speakerLayout: "5.1.2"
        )
        XCTAssertEqual(sdrAuto.prefix + sdrAuto.detail, "Oppdaget automatisk: Stua\u{00A0}· SDR\u{00A0}· 5.1.2")

        let hdrAuto = SettingsAudioVideoSectionView.roomProfileNaturalSubtitle(
            lockMode: .auto,
            supportsDolbyVision: false,
            supportsHDR10: true,
            supportsHLG: false,
            activeRoomName: "Stua",
            speakerLayout: "5.1.2",
            supportsAtmos: true
        )
        XCTAssertEqual(hdrAuto.prefix + hdrAuto.detail, "Oppdaget automatisk: Stua\u{00A0}· HDR10+\u{00A0}· Atmos 5.1.2")

        XCTAssertEqual(SettingsSubtitlesSectionView.kveldslysRowAxis, .horizontal)
        XCTAssertTrue(SettingsSubtitlesSectionView.showsLiveSubtitlePreviewStrip)
        XCTAssertGreaterThanOrEqual(SettingsSubtitlePreviewStripView.stripHeight, 76)
        XCTAssertLessThanOrEqual(SettingsSubtitlePreviewStripView.stripHeight, 84)
        XCTAssertEqual(SettingsSubtitlePreviewStripView.previewPointSize(for: .small), 22.0)
        XCTAssertEqual(SettingsSubtitlePreviewStripView.previewPointSize(for: .normal), 26.0)
        XCTAssertEqual(SettingsSubtitlePreviewStripView.previewPointSize(for: .large), 30.0)

        XCTAssertGreaterThanOrEqual(SettingsStorageCapacityCard.barHeight, 10.0)
        XCTAssertEqual(
            SettingsServerDiagnosticsSectionView.clearCacheRowTitle(formattedCacheSize: "5,7 MB", cacheBytes: 5_976_883),
            "Tøm hurtigbuffer\u{00A0}· 5,7 MB"
        )
        XCTAssertEqual(
            SettingsServerDiagnosticsSectionView.clearCacheRowTitle(formattedCacheSize: "0 MB", cacheBytes: 0),
            "Tøm hurtigbuffer"
        )

        let scope = try IsolatedDefaultsScope(prefix: "luna.test.e2.settings")
        defer { scope.cleanup() }
        let comfort = ComfortPreferences(defaults: scope.defaults)
        let stripFit = UIHostingController(
            rootView: SettingsSubtitlePreviewStripView(comfort: comfort)
        ).sizeThatFits(in: CGSize(width: 1200, height: 240))
        XCTAssertGreaterThan(stripFit.width, 400)
        XCTAssertLessThanOrEqual(stripFit.height, 140)
    }

    @MainActor
    func testPlayerCurtainOpacityScrubberDeltaOutlineDrawersAndHUDFormatting() throws {
        try assertRGB(PlayerCurtainBackdropView.opaqueCinemaBlack, r: 5, g: 4, b: 3)
        XCTAssertEqual(PlayerCurtainBackdropView.backdropBaseOpacity, 1.0, accuracy: 0.001)
        XCTAssertFalse(PlayerCurtainBackdropView.leaksBackdropArtwork)

        XCTAssertFalse(PlayerBottomBarView.shouldSuppressFloatingNextPill(activeSeriesOverlay: .none))
        XCTAssertFalse(PlayerBottomBarView.shouldSuppressFloatingNextPill(activeSeriesOverlay: .skipPrompt))
        XCTAssertTrue(PlayerBottomBarView.shouldSuppressFloatingNextPill(activeSeriesOverlay: .nextEpisodeCard))
        XCTAssertTrue(PlayerBottomBarView.shouldShowEndsAtLabel(activeQuickPanel: nil))
        XCTAssertFalse(PlayerBottomBarView.shouldShowEndsAtLabel(activeQuickPanel: .subtitles))
        XCTAssertTrue(PlayerBottomBarView.showsActiveIndicatorDot(for: .subtitles, isOpenPopover: true, hasActiveSubtitle: true, hasCustomAudioAdjustment: false))
        XCTAssertFalse(PlayerBottomBarView.showsActiveIndicatorDot(for: .subtitles, isOpenPopover: true, hasActiveSubtitle: false, hasCustomAudioAdjustment: false))

        XCTAssertEqual(TimelineScrubberLeafView.scrubDeltaFillOpacity, 0.42, accuracy: 0.001)
        let fwd = TimelineScrubberLeafView.scrubTrackSegments(originRatio: 0.35, targetRatio: 0.67)
        XCTAssertEqual(fwd.solidStartRatio, 0.0, accuracy: 0.001)
        XCTAssertEqual(fwd.solidEndRatio, 0.35, accuracy: 0.001)
        XCTAssertEqual(fwd.deltaStartRatio, 0.35, accuracy: 0.001)
        XCTAssertEqual(fwd.deltaEndRatio, 0.67, accuracy: 0.001)

        let back = TimelineScrubberLeafView.scrubTrackSegments(originRatio: 0.67, targetRatio: 0.35)
        XCTAssertEqual(back.solidEndRatio, 0.35, accuracy: 0.001)
        XCTAssertEqual(back.deltaStartRatio, 0.35, accuracy: 0.001)
        XCTAssertEqual(back.deltaEndRatio, 0.67, accuracy: 0.001)

        XCTAssertEqual(TimelineScrubberLeafView.barHeight(isScrubbing: false, isTimelineFocused: true), 6.0, accuracy: 0.01)
        XCTAssertLessThan(
            TimelineScrubberLeafView.barHeight(isScrubbing: false, isTimelineFocused: false),
            TimelineScrubberLeafView.barHeight(isScrubbing: false, isTimelineFocused: true)
        )
        XCTAssertTrue(TimelineScrubberLeafView.showsKnobFocusHalo(isScrubbing: false, isTimelineFocused: true))
        XCTAssertFalse(TimelineScrubberLeafView.showsKnobFocusHalo(isScrubbing: false, isTimelineFocused: false))
        XCTAssertGreaterThan(ScrubPreviewBubbleView.thumbnailInnerBorderWidth, 0)
        XCTAssertTrue(SeriesResumeBannerView.encapsulatesUpHintInsideActionPill)

        let p100 = try XCTUnwrap(SubtitleOverlayView.makePlainStyledPair("Test", pointSize: 42, preset: .white100, rangeMode: .hdr10, applyOutline: true).outline)
        let p50 = try XCTUnwrap(SubtitleOverlayView.makePlainStyledPair("Test", pointSize: 42, preset: .soft50, rangeMode: .hdr10, applyOutline: true).outline)
        let w100 = (p100.attribute(.strokeWidth, at: 0, effectiveRange: nil) as? NSNumber)?.doubleValue ?? 0
        let w50 = (p50.attribute(.strokeWidth, at: 0, effectiveRange: nil) as? NSNumber)?.doubleValue ?? 0
        XCTAssertGreaterThan(w100, w50)

        XCTAssertEqual(PlayerQuickPanelView.sourceHeaderResumeLabel(currentSeconds: 1122), "Fortsetter ved 18:42")
        XCTAssertNil(PlayerQuickPanelView.sourceHeaderResumeLabel(currentSeconds: 0))
        XCTAssertTrue(PlayerQuickPanelView.hdr10SwitchRowShowsChevron)

        let nextSummary = TvNextEpisodeSummary(itemId: "ep:5", season: 2, episode: 5, title: "Eksempel", runtimeSeconds: 2880)
        XCTAssertEqual(SeriesNextEpisodeCardView.headerMetadataLabel(for: nextSummary), "Neste episode\u{00A0}· S2 E5\u{00A0}· 48 min")

        XCTAssertEqual(NerdHUDView.formatBitrateSummary(instantMbps: nil, averageMbps: nil), "Måler…")
        XCTAssertEqual(NerdHUDView.formatBitrateSummary(instantMbps: 42.5, averageMbps: 38.0), "42,5 Mbps (snitt 38,0 Mbps)")
        XCTAssertEqual(NerdHUDView.formatBufferAndNetworkSummary(throughputMbps: nil, forwardBufferSeconds: 0, readerWindowAheadBytes: nil, sessionCacheForwardBytes: 0), "Måler…")
        XCTAssertEqual(NerdHUDView.formatBufferAndNetworkSummary(throughputMbps: 120, forwardBufferSeconds: 12.5, readerWindowAheadBytes: nil, sessionCacheForwardBytes: 0), "120 Mbps · 12,5 s buffer")
        XCTAssertEqual(NerdHUDView.formatEditionAndMemorySummary(tierLabel: "På NVMe", rssMb: nil, sessionCacheLabel: nil), "På NVMe")
        XCTAssertEqual(NerdHUDView.formatEditionAndMemorySummary(tierLabel: "På NVMe", rssMb: 412, sessionCacheLabel: "+2,5 MiB RAM-buffer"), "På NVMe · 412 MB RAM · +2,5 MiB RAM-buffer")
    }

    @MainActor
    func testUpdatedPlayerAndSearchViewsRenderWithin1080pBounds() throws {
        let scope = try IsolatedDefaultsScope(prefix: "luna.test.e2.render")
        defer { scope.cleanup() }
        let store = AppSessionStore(defaults: scope.defaults)
        let engine = try LunaApp.makeSharedEngine()
        defer {
            PlayerAudioSessionCoordinator.shared.cancelDeferredDisplayCriteriaReset()
            engine.stop(resetDisplayCriteria: true)
        }
        let vm = PlayerViewModel(engine: engine, comfort: store.comfort, bindOnInit: false)
        defer { vm.cancelAllSessionTasks() }
        let req = PreviewMockFixtures.playerLaunchRequest(for: .playerSubtitles)
        vm.configurePreviewPlayback(
            request: req,
            session: PreviewMockFixtures.playerSession(for: .playerSubtitles),
            client: nil
        )
        let canvas = CGSize(width: 1920, height: 1080)

        let personFit = UIHostingController(
            rootView: PersonPillButton(
                member: TvCastMember(personId: 10, name: "Timothée Chalamet", character: "Eksempelrolle"),
                client: nil,
                avatarSize: 52,
                compact: true,
                action: {}
            )
        ).sizeThatFits(in: canvas)
        XCTAssertGreaterThan(personFit.width, 180)
        XCTAssertLessThanOrEqual(personFit.height, 96)

        for tab in PlayerQuickPanelTab.allCases {
            let panel = PlayerQuickPanelView(viewModel: vm, comfort: store.comfort, tab: tab, onClose: { _ in })
            let fit = UIHostingController(rootView: panel).sizeThatFits(in: canvas)
            XCTAssertGreaterThan(fit.width, 400)
            XCTAssertLessThanOrEqual(fit.height, 1080)
        }

        struct BannerHost: View {
            @FocusState private var prompt: SeriesPromptControl?
            var body: some View {
                SeriesResumeBannerView(seconds: 1122, focusBinding: $prompt, onRestart: {})
            }
        }
        let bannerFit = UIHostingController(rootView: BannerHost()).sizeThatFits(in: canvas)
        XCTAssertGreaterThan(bannerFit.width, 280)
        XCTAssertLessThanOrEqual(bannerFit.height, 120)
    }

    private func assertRGB(_ color: Color, r: Double, g: Double, b: Double, file: StaticString = #filePath, line: UInt = #line) throws {
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var cr: CGFloat = 0, cg: CGFloat = 0, cb: CGFloat = 0, ca: CGFloat = 0
        XCTAssertTrue(resolved.getRed(&cr, green: &cg, blue: &cb, alpha: &ca), file: file, line: line)
        XCTAssertEqual(Double(cr), r / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(cg), g / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(cb), b / 255.0, accuracy: 0.01, file: file, line: line)
    }
}
