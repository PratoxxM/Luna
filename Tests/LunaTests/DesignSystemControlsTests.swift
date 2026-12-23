import CoreGraphics
import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import Luna

final class DesignSystemControlsTests: XCTestCase {
    @MainActor
    func testSegmentedWellAntiqueToggleRecessedWellInlineStepperAndFilterRail() throws {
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

        try assertRGB(LunaRecessedToggleWell.wellFillColor, r: 20, g: 16, b: 12)
        XCTAssertEqual(LunaRecessedToggleWell.wellPadding, 4.0, accuracy: 0.01)
        XCTAssertEqual(LunaRecessedToggleWell.wellOuterHeight, 50.0, accuracy: 0.01)

        try assertRGB(LunaInlineSyncStepper.wellFillColor, r: 20, g: 16, b: 12)
        XCTAssertEqual(LunaInlineSyncStepper.formattedOffset(0), "0 ms")
        XCTAssertEqual(LunaInlineSyncStepper.formattedOffset(50), "+50 ms")
        XCTAssertEqual(LunaInlineSyncStepper.formattedOffset(-25), "\u{2212}25 ms")
        XCTAssertFalse(LunaInlineSyncStepper.isCenterResetEnabled(offsetMs: 0, isEnabled: true))
        XCTAssertTrue(LunaInlineSyncStepper.isCenterResetEnabled(offsetMs: 25, isEnabled: true))
        XCTAssertFalse(LunaInlineSyncStepper.isCenterResetEnabled(offsetMs: 25, isEnabled: false))
        XCTAssertEqual(
            LunaInlineSyncStepper.centerTextColor(offsetMs: 50, isFocused: true, isHDRSafe: true),
            LunaTheme.hdrSafeTextPrimary
        )
        XCTAssertEqual(
            LunaInlineSyncStepper.centerTextColor(offsetMs: 50, isFocused: false, isHDRSafe: true),
            LunaTheme.primaryRestingIconColor
        )

        let bounds = CGSize(width: 960, height: 120)
        for offset in [0, 50] {
            for hdrSafe in [false, true] {
                let wellFit = UIHostingController(
                    rootView: LunaRecessedToggleWell(isOn: offset != 0, isFocused: false, isHDRSafe: hdrSafe)
                ).sizeThatFits(in: bounds)
                XCTAssertEqual(wellFit.height, 50.0, accuracy: 1.0)

                let stepper = LunaInlineSyncStepper(
                    offsetMs: offset,
                    isHDRSafe: hdrSafe,
                    onMinus: {},
                    onReset: {},
                    onPlus: {}
                )
                let fit = UIHostingController(rootView: stepper).sizeThatFits(in: bounds)
                XCTAssertGreaterThan(fit.width, 220)
                XCTAssertLessThanOrEqual(fit.height, 96)
            }
        }

        // Unified recessed capsule filter rail matches compact 48 pt pill height
        struct RailHost: View {
            @FocusState var focused: TvSearchKindFilter?
            @Namespace var ns
            var body: some View {
                LunaFilterSegmentedRail(
                    options: TvSearchKindFilter.mediaOnlyCases.map { LunaSegmentedOption($0, title: $0.label) },
                    selection: .all,
                    focused: $focused,
                    focusValue: { $0 },
                    defaultFocusValue: .all,
                    focusNamespace: ns,
                    onSelect: { _ in }
                )
            }
        }
        XCTAssertEqual(UIHostingController(rootView: RailHost()).sizeThatFits(in: CGSize(width: 900, height: 120)).height, 48.0, accuracy: 0.5)

        // Tactile dropdown chip for Sesong X ⌄ vs lowered inline underline
        XCTAssertTrue(LunaUnderlineTabButton.usesDropdownChipStyle(trailingSystemImage: "chevron.down"))
        XCTAssertFalse(LunaUnderlineTabButton.usesDropdownChipStyle(trailingSystemImage: nil))
        XCTAssertFalse(LunaUnderlineTabButton.showsRestingUnderline(isActive: true, isFocused: false, trailingSystemImage: "chevron.down"))
        XCTAssertTrue(LunaUnderlineTabButton.showsRestingUnderline(isActive: true, isFocused: false, trailingSystemImage: nil))
        try assertRGB(LunaUnderlineTabButton.dropdownChipRestingFill, r: 34, g: 26, b: 19)
        XCTAssertGreaterThanOrEqual(LunaUnderlineTabButton.restingUnderlineOffsetY, 9.0)

        // Person pill focus tokens, monograms & portrait detection
        XCTAssertEqual(PersonPillButton.focusedBorderWidth, 2.0, accuracy: 0.01)
        XCTAssertEqual(PersonPillButton.focusedGlowOpacity, LunaFocusStyle.cardGlowOpacity, accuracy: 0.001)
        XCTAssertEqual(PersonPillButton.monogramInitials(for: "Timothée Chalamet"), "TC")
        XCTAssertEqual(PersonPillButton.monogramInitials(for: "Zendaya"), "Z")
        XCTAssertEqual(PersonPillButton.monogramInitials(for: "Rebecca Ferguson"), "RF")
        XCTAssertEqual(PersonPillButton.monogramInitials(for: "   "), "?")
        XCTAssertFalse(PersonPillButton.hasRealPortraitURL(nil))
        XCTAssertFalse(PersonPillButton.hasRealPortraitURL(""))
        XCTAssertFalse(PersonPillButton.hasRealPortraitURL("/preview-art/sand-poster.png"))
        XCTAssertTrue(PersonPillButton.hasRealPortraitURL("/preview-art/person-portrait.png"))
        XCTAssertTrue(PersonPillButton.hasRealPortraitURL("/img/profile.jpg"))
        let personFit = UIHostingController(
            rootView: PersonPillButton(
                member: TvCastMember(personId: 10, name: "Timothée Chalamet", character: "Eksempelrolle"),
                client: nil,
                avatarSize: 52,
                compact: true,
                action: {}
            )
        ).sizeThatFits(in: CGSize(width: 1920, height: 1080))
        XCTAssertGreaterThan(personFit.width, 180)
        XCTAssertLessThanOrEqual(personFit.height, 96)
    }

    @MainActor
    func testSearchChromeStylerTokensKeyLabelsAndFieldCuration() throws {
        try assertUIRGB(NativeTVSearchChromeStyler.searchFieldBaseUIColor, r: 27, g: 21, b: 16)
        try assertUIRGB(NativeTVSearchChromeStyler.searchFieldFocusedFillUIColor, r: 39, g: 31, b: 23)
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
        let existingLeftView = UIImageView(frame: CGRect(x: 0, y: 0, width: 56, height: 56))
        existingLeftView.image = UIImage(
            systemName: "magnifyingglass",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 48, weight: .regular)
        )
        textField.leftView = existingLeftView
        textField.leftViewMode = .always
        NativeTVSearchChromeStyler.applySearchFieldStyling(to: textField, placeholderText: "Søk...", isHeaderFocused: false)
        XCTAssertEqual(textField.frame, rawFrame)
        XCTAssertTrue(textField.leftView === existingLeftView)
        XCTAssertEqual(textField.font, LunaTheme.Font.searchFieldUIFont(weight: .medium))
        XCTAssertEqual(textField.layer.cornerRadius, 16, accuracy: 0.1)
        let restingRim = try XCTUnwrap(textField.layer.sublayers?.first(where: { $0.name == "luna.searchField.specularRim" }) as? CAGradientLayer)
        let restingMask = try XCTUnwrap(restingRim.mask as? CAShapeLayer)
        XCTAssertEqual(restingMask.lineWidth, 1.0, accuracy: 0.05)
        XCTAssertLessThanOrEqual(max(existingLeftView.image?.size.width ?? 0, existingLeftView.image?.size.height ?? 0), 34.0)
        XCTAssertEqual(
            existingLeftView.preferredSymbolConfiguration,
            UIImage.SymbolConfiguration(pointSize: 25.0, weight: .medium, scale: .medium)
        )

        // Idempotent focused styling updates rim width and tint without mutating frame or replacing leftView
        NativeTVSearchChromeStyler.applySearchFieldStyling(to: textField, placeholderText: "Søk...", isHeaderFocused: true)
        XCTAssertEqual(textField.frame, rawFrame)
        XCTAssertTrue(textField.leftView === existingLeftView)
        let focusedRim = try XCTUnwrap(textField.layer.sublayers?.first(where: { $0.name == "luna.searchField.specularRim" }) as? CAGradientLayer)
        let focusedMask = try XCTUnwrap(focusedRim.mask as? CAShapeLayer)
        XCTAssertEqual(focusedMask.lineWidth, 1.75, accuracy: 0.05)
        XCTAssertEqual(focusedRim.locations?.count, 3)

        let font = LunaTheme.Font.searchFieldUIFont()
        XCTAssertGreaterThanOrEqual(font.pointSize, LunaTheme.Font.minimumPointSizeFloor)
        XCTAssertEqual(font.pointSize, 30.0, accuracy: 0.1)

        XCTAssertEqual(NativeTVSearchChromeStyler.restingRimBorderWidth, 1.0, accuracy: 0.01)
        try assertUIRGB(NativeTVSearchChromeStyler.searchFieldRestingRimUIColor, r: 61, g: 46, b: 32)
        // Ensure no custom dictation hint layer is attached inside the search field
        // (tvOS 26 already renders native dictation text beside the field).
        XCTAssertFalse(LunaCopy.searchDictationHint.isEmpty)
        XCTAssertNil(textField.rightView)
        XCTAssertNil(textField.layer.sublayers?.first(where: { $0.name == "luna.searchField.dictationHint" }))

        // Non-UIView UIFocusEnvironment parented to searchController/searchBar counts as search header,
        // while SearchResultsHostingController and external environments (e.g. top bar) do not.
        let resultsHost = SearchResultsHostingController(rootView: AnyView(EmptyView()))
        let searchController = UISearchController(searchResultsController: resultsHost)
        let container = ObsidianSearchContainerViewController(
            searchController: searchController,
            resultsHostingController: resultsHost,
            placeholder: "Søk..."
        )
        let barEnv = MockSearchFocusEnvironment(parent: searchController.searchBar)
        let controllerEnv = MockSearchFocusEnvironment(parent: searchController)
        let resultsEnv = MockSearchFocusEnvironment(parent: resultsHost)
        let externalEnv = MockSearchFocusEnvironment(parent: nil)
        XCTAssertTrue(container.searchController.searchResultsController === resultsHost)
        XCTAssertTrue(container.isEnvironmentInSearchHeader(barEnv))
        XCTAssertTrue(container.isEnvironmentInSearchHeader(controllerEnv))
        XCTAssertFalse(container.isEnvironmentInSearchHeader(resultsEnv))
        XCTAssertFalse(container.isEnvironmentInSearchHeader(externalEnv))
        XCTAssertFalse(container.resolveCurrentHeaderFocusState())
        container.requestSearchBarFocusOnAppear(forcePreviewVisualFocus: true)
        XCTAssertTrue(container.resolveCurrentHeaderFocusState())
        container.resignHeaderFocusPreference()
        XCTAssertFalse(container.resolveCurrentHeaderFocusState())

        // The invisible top escape target only exists where there is a top bar to escape to.
        XCTAssertTrue(ObsidianSearchContainerViewController.shouldArmTopEscape(isRootTab: true, isHeaderFocused: true))
        XCTAssertFalse(ObsidianSearchContainerViewController.shouldArmTopEscape(isRootTab: true, isHeaderFocused: false))
        XCTAssertFalse(ObsidianSearchContainerViewController.shouldArmTopEscape(isRootTab: false, isHeaderFocused: true))

        // Chrome stripping hides full-width backdrops but keeps medium-width native material
        // (e.g. a dictation hint) and its label visible.
        let chromeRoot = UIView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let backdrop = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
        backdrop.frame = CGRect(x: 0, y: 0, width: 1920, height: 100)
        let hint = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
        hint.frame = CGRect(x: 500, y: 120, width: 900, height: 60)
        let hintLabel = UILabel(frame: hint.bounds)
        hintLabel.text = "Hint"
        hint.contentView.addSubview(hintLabel)
        chromeRoot.addSubview(backdrop)
        chromeRoot.addSubview(hint)
        var visited = Set<ObjectIdentifier>()
        NativeTVSearchChromeStyler.stripChromeRecursively(
            in: chromeRoot,
            containerView: chromeRoot,
            sentinel: UIView(),
            containerWidth: 1920,
            visited: &visited
        )
        XCTAssertTrue(backdrop.isHidden)
        XCTAssertFalse(hint.isHidden)
        XCTAssertNotNil(hint.effect)
        XCTAssertFalse(hintLabel.isHidden)
    }

    @MainActor
    func testAtmosphereFocusLayoutAndCraftTokens() throws {
        // 1. Cohesive night sky & larger crescent moon aura
        try assertRGB(LunaCrescentMarkView.moonlightAuraColor, r: 212, g: 182, b: 126)
        XCTAssertEqual(LunaTopBarView.topBarEmblemSize, 36, accuracy: 0.1)
        let stars = AmbientBackdropView.nordicStars
        XCTAssertFalse(stars.isEmpty)
        XCTAssertTrue(stars.allSatisfy { $0.x <= 0.60 && $0.y <= 0.14 })

        // 2. Utility top-bar buttons never wear a false focus rim or floating underline at rest
        XCTAssertFalse(TopBarTabPillButton.usesSpecularFocusRim(isActive: true, isFocused: false, isIconOnly: true))
        XCTAssertTrue(TopBarTabPillButton.usesSpecularFocusRim(isActive: true, isFocused: true, isIconOnly: true))
        XCTAssertFalse(TopBarTabPillButton.shouldShowUtilityActiveUnderline(isActive: true, isFocused: false, isBarFocused: false))
        XCTAssertFalse(TopBarTabPillButton.shouldShowUtilityActiveUnderline(isActive: true, isFocused: false, isBarFocused: true))
        XCTAssertFalse(TopBarTabPillButton.shouldShowUtilityActiveUnderline(isActive: true, isFocused: true, isBarFocused: true))

        // 3. Double-edge card focus & authoritative primary CTA tokens
        XCTAssertEqual(LunaFocusStyle.cardInnerSeparatorWidth, 1.0, accuracy: 0.01)
        XCTAssertGreaterThan(LunaFocusStyle.cardGlowOpacity, 0.18)
        XCTAssertEqual(LunaTheme.primaryCTAFocusedBorderWidth, 1.75, accuracy: 0.01)
        try assertRGB(LunaTheme.cardFocusInnerSeparator, r: 13, g: 10, b: 7)
        try assertRGB(LunaTheme.primaryCTAFocusedTop, r: 58, g: 43, b: 30)
        try assertRGB(LunaTheme.primaryCTAFocusedBottom, r: 32, g: 23, b: 16)

        // 4. Settings sidebar & straight right-column alignment
        XCTAssertEqual(SettingsView.sidebarRowTextColor(isFocused: false, isSelected: true), LunaTheme.linenPrimary)
        XCTAssertEqual(SettingsView.sidebarRowIconColor(isFocused: false, isSelected: true), LunaTheme.primaryRestingIconColor)
        XCTAssertEqual(SettingsAdvancedSectionView.menuDisplayRowAxis, .horizontal)
        XCTAssertEqual(SettingsAdvancedSectionView.dualLayerRowAxis, .horizontal)

        // 5. Home rhythm, Search shelf tail clipping, Season underline tab & Overview sheet
        XCTAssertEqual(HomeView.contentTopPadding, 130, accuracy: 0.1)
        XCTAssertEqual(ShelfRowView.backdropTrailingClearTailWidth, 50, accuracy: 0.1)
        XCTAssertEqual(LunaUnderlineTabButton.restingUnderlineHeight, 2.0, accuracy: 0.01)
        XCTAssertEqual(LunaUnderlineTabButton.resolveChevronColor(isFocused: false, isActive: true), LunaTheme.primaryRestingIconColor)
        XCTAssertFalse(DetailOverviewSheetView.showsQuoteBar)

        // 6. Warm champagne NVMe tag, softer corner badges & balanced icon weights
        try assertRGB(SourceCandidateRowView.tagTextColor(for: .nvme, hdrSafe: false), r: 210, g: 180, b: 126)
        try assertRGB(SourceCandidateRowView.tagFillColor(for: .nvme), r: 40, g: 31, b: 22)
        try assertRGB(SourceCandidateRowView.tagFillColor(for: .stream), r: 29, g: 23, b: 17)
        XCTAssertEqual(LunaArtBadge.badgeMinWidth, 92, accuracy: 0.1)
        XCTAssertEqual(LunaIconButton.resolvedSymbolWeight(for: "checkmark"), .semibold)
        XCTAssertEqual(LunaIconButton.resolvedSymbolWeight(for: "plus"), .semibold)
        XCTAssertEqual(LunaIconButton.resolvedSymbolWeight(for: "eye"), .medium)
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

        let engine = try LunaApp.makeSharedPlaybackEngine()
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
}

@MainActor
private final class MockSearchFocusEnvironment: NSObject, UIFocusEnvironment {
    weak var parentFocusEnvironment: (any UIFocusEnvironment)?
    var preferredFocusEnvironments: [any UIFocusEnvironment] { [] }
    var focusItemContainer: (any UIFocusItemContainer)? { nil }

    init(parent: (any UIFocusEnvironment)?) {
        self.parentFocusEnvironment = parent
        super.init()
    }

    func setNeedsFocusUpdate() {}
    func updateFocusIfNeeded() {}
    func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool { true }
    func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {}
}
