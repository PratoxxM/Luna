import AetherBridge
import CoreGraphics
import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import Luna

final class DesignSystemControlsTests: XCTestCase {
    @MainActor
    func testSegmentedWellAntiqueToggleAndSyncStepperControls() throws {
        try assertRGB(LunaSegmentedControl<Int>.wellFillColor, r: 20, g: 16, b: 12)
        try assertRGB(LunaTheme.segmentSelectedFill, r: 38, g: 29, b: 21)
        try assertRGB(LunaSegmentedControlState.selectedUnfocused.textColor(hdrSafe: false), r: 200, g: 172, b: 120)
        try assertRGB(LunaSegmentedControlState.selectedUnfocused.textColor(hdrSafe: true), r: 200, g: 172, b: 120)
        XCTAssertEqual(LunaSegmentedControlState.selectedUnfocused.fillColor, LunaTheme.segmentSelectedFill)
        XCTAssertEqual(LunaSegmentedControlState.selectedFocused.textColor(hdrSafe: true), LunaTheme.hdrSafeTextPrimary)

        try assertRGB(LunaToggleSwitch.resolveTrackFill(isOn: true, isFocused: false), r: 110, g: 86, b: 56)
        try assertRGB(LunaToggleSwitch.resolveTrackFill(isOn: true, isFocused: true), r: 125, g: 98, b: 64)
        try assertRGB(LunaToggleSwitch.resolveThumbFill(isOn: true, isFocused: false, hdrSafe: false), r: 230, g: 218, b: 202)
        XCTAssertEqual(LunaToggleSwitch.resolveThumbFill(isOn: true, isFocused: false, hdrSafe: true), LunaTheme.toggleOnThumbHDRSafe)
        XCTAssertEqual(LunaToggleSwitch.resolveThumbFill(isOn: true, isFocused: true, hdrSafe: true), LunaTheme.hdrSafeTextPrimary)

        let bounds = CGSize(width: 960, height: 120)
        for isNonZero in [false, true] {
            for hdrSafe in [false, true] {
                let stepper = LunaSyncStepperControl(
                    minusLabel: "−25 ms",
                    plusLabel: "+25 ms",
                    resetTitle: LunaCopy.audioSyncResetTitle,
                    isNonZero: isNonZero,
                    compact: true,
                    hdrSafe: hdrSafe,
                    onMinus: {},
                    onReset: {},
                    onPlus: {}
                )
                let fit = UIHostingController(rootView: stepper).sizeThatFits(in: bounds)
                XCTAssertGreaterThan(fit.width, 160)
                XCTAssertLessThanOrEqual(fit.height, 96)
            }
        }
    }

    @MainActor
    func testSearchChromeStylerTokensKeyLabelsAndFieldCuration() throws {
        try assertUIRGB(NativeTVSearchChromeStyler.searchFieldBaseUIColor, r: 29, g: 22, b: 17)
        try assertUIRGB(NativeTVSearchChromeStyler.specialKeyFillUIColor, r: 38, g: 30, b: 23)

        XCTAssertTrue(NativeTVSearchChromeStyler.isSpecialKeyboardKeyLabel("123"))
        XCTAssertTrue(NativeTVSearchChromeStyler.isSpecialKeyboardKeyLabel("SPACE"))
        XCTAssertTrue(NativeTVSearchChromeStyler.isSpecialKeyboardKeyLabel("⌫"))
        XCTAssertTrue(NativeTVSearchChromeStyler.isSpecialKeyboardKeyLabel("delete"))
        XCTAssertTrue(NativeTVSearchChromeStyler.isSpecialKeyboardKeyLabel("backspace"))
        XCTAssertFalse(NativeTVSearchChromeStyler.isSpecialKeyboardKeyLabel("a"))
        XCTAssertFalse(NativeTVSearchChromeStyler.isSpecialKeyboardKeyLabel("z"))

        XCTAssertEqual(NativeTVSearchChromeStyler.curatedHorizontalInset(forContainerWidth: 1920), 390, accuracy: 0.5)
        XCTAssertEqual(NativeTVSearchChromeStyler.curatedHorizontalInset(forContainerWidth: 1760), 310, accuracy: 0.5)
        XCTAssertEqual(NativeTVSearchChromeStyler.curatedHorizontalInset(forContainerWidth: 960), 0, accuracy: 0.5)

        let rawFrame = CGRect(x: 80, y: 10, width: 1760, height: 72)
        let textField = UITextField(frame: rawFrame)
        let existingLeftView = UIView(frame: CGRect(x: 0, y: 0, width: 32, height: 32))
        textField.leftView = existingLeftView
        textField.leftViewMode = .always
        NativeTVSearchChromeStyler.applySearchFieldStyling(to: textField, placeholderText: "Søk...")
        XCTAssertEqual(textField.frame, rawFrame)
        XCTAssertTrue(textField.leftView === existingLeftView)
        XCTAssertEqual(textField.font, LunaTheme.Font.searchFieldUIFont(weight: .medium))
        XCTAssertEqual(textField.layer.cornerRadius, 16, accuracy: 0.1)

        let font = LunaTheme.Font.searchFieldUIFont()
        XCTAssertGreaterThanOrEqual(font.pointSize, LunaTheme.Font.minimumPointSizeFloor)
        XCTAssertEqual(font.pointSize, 30.0, accuracy: 0.1)
    }

    @MainActor
    func testOnboardingPairingPlaquesAndHDRPlayerOverlays() throws {
        try assertRGB(PairingOnboardingView.digitColor, r: 210, g: 180, b: 126)
        try assertRGB(LunaTheme.pairingTileTop, r: 33, g: 26, b: 20)
        try assertRGB(LunaTheme.pairingTileBottom, r: 24, g: 19, b: 14)

        let scope = try IsolatedDefaultsScope(prefix: "luna.test.ds.onboarding")
        defer { scope.cleanup() }
        let store = AppSessionStore(defaults: scope.defaults)
        let onboardingHost = UIHostingController(
            rootView: PairingOnboardingView(isPreviewMode: true).environment(store)
        )
        let onboardingFit = onboardingHost.sizeThatFits(in: CGSize(width: 1920, height: 1080))
        XCTAssertGreaterThan(onboardingFit.width, 400)
        XCTAssertLessThanOrEqual(onboardingFit.height, 1080)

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

        XCTAssertFalse(ResolvingCurtainView.showsTechnicalSourcePill)
        XCTAssertEqual(
            LunaPillButton.resolveLabelForeground(
                isFocused: false,
                isSelected: true,
                emphasizedSelection: true,
                prominence: .glassPill,
                accent: .amber,
                hdrSafe: true
            ),
            LunaTheme.primaryRestingIconColor
        )

        let canvas = CGSize(width: 1920, height: 1080)
        for tab in PlayerQuickPanelTab.allCases {
            let panel = PlayerQuickPanelView(viewModel: vm, comfort: store.comfort, tab: tab, onClose: { _ in })
            let fit = UIHostingController(rootView: panel).sizeThatFits(in: canvas)
            XCTAssertGreaterThan(fit.width, 400)
            XCTAssertLessThanOrEqual(fit.height, 1080)
        }

        let nextEp = TvNextEpisodeSummary(itemId: "episode:test:2", season: 1, episode: 2, title: "Andre episode")
        struct FocusWrapper: View {
            let nextEp: TvNextEpisodeSummary
            @FocusState private var prompt: SeriesPromptControl?
            var body: some View {
                VStack(spacing: 24) {
                    SeriesNextEpisodeCardView(
                        next: nextEp,
                        seriesTitle: "Testserie",
                        client: nil,
                        autoPlayEnabled: true,
                        remainingCountdownSeconds: 10,
                        focusBinding: $prompt,
                        onPlayNow: {},
                        onDismiss: {}
                    )
                    SeriesResumeBannerView(seconds: 900, focusBinding: $prompt, onRestart: {})
                    ScrubPreviewBubbleView(
                        targetSeconds: 1200,
                        originSeconds: 600,
                        previewImage: nil,
                        drawsInCompositorView: false,
                        onMountCompositorView: { _ in }
                    )
                    PlayerFatalErrorOverlayView(
                        message: "Avspillingsfeil i test.",
                        canPickSource: true,
                        onRetry: {},
                        onPickSource: {},
                        onDismiss: {}
                    )
                }
            }
        }
        let overlaysFit = UIHostingController(rootView: FocusWrapper(nextEp: nextEp)).sizeThatFits(in: canvas)
        XCTAssertGreaterThan(overlaysFit.width, 400)
    }

    private func assertRGB(_ color: Color, r: Double, g: Double, b: Double, file: StaticString = #filePath, line: UInt = #line) throws {
        try assertUIRGB(UIColor(color), r: r, g: g, b: b, file: file, line: line)
    }

    private func assertUIRGB(_ color: UIColor, r: Double, g: Double, b: Double, file: StaticString = #filePath, line: UInt = #line) throws {
        let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var cr: CGFloat = 0, cg: CGFloat = 0, cb: CGFloat = 0, ca: CGFloat = 0
        XCTAssertTrue(resolved.getRed(&cr, green: &cg, blue: &cb, alpha: &ca), file: file, line: line)
        XCTAssertEqual(Double(cr), r / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(cg), g / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(cb), b / 255.0, accuracy: 0.01, file: file, line: line)
    }
}
