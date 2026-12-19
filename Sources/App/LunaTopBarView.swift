import SwiftUI
import UIKit

@MainActor
private final class TopBarFocusStateBox {
    var wasBarFocused: Bool = false
    var lastHighlightedTab: MainNavigationTab

    init(initialTab: MainNavigationTab) {
        self.lastHighlightedTab = initialTab
    }
}

struct LunaTopBarView: View {
    static let contentTopPadding: CGFloat = LunaTokens.Layout.contentTop
    static let focusDebounceNanoseconds: UInt64 = LunaTokens.Motion.focusSelectDebounceNanoseconds
    nonisolated static let topBarEmblemSize: CGFloat = 36
    nonisolated static let emblemToTabsSpacing: CGFloat = 28
    nonisolated static let primaryTabSpacing: CGFloat = 16

    @Binding var selectedTab: MainNavigationTab
    var focusRequestNonce: Int = 0
    var isUpwardBridgeEnabled: Bool = false
    var suppressesInitialDefaultFocus: Bool = false
    var onFocusPresenceChanged: (Bool) -> Void = { _ in }
    var onRequestDownwardContentFocus: (MainNavigationTab) -> Void = { _ in }

    @FocusState private var focusedTab: MainNavigationTab?
    @State private var stateBox: TopBarFocusStateBox
    @State private var activeRedirectToken: Int = 0
    @Namespace private var topBarFocusNamespace

    init(
        selectedTab: Binding<MainNavigationTab>,
        focusRequestNonce: Int = 0,
        isUpwardBridgeEnabled: Bool = false,
        suppressesInitialDefaultFocus: Bool = false,
        onFocusPresenceChanged: @escaping (Bool) -> Void = { _ in },
        onRequestDownwardContentFocus: @escaping (MainNavigationTab) -> Void = { _ in }
    ) {
        self._selectedTab = selectedTab
        self.focusRequestNonce = focusRequestNonce
        self.isUpwardBridgeEnabled = isUpwardBridgeEnabled
        self.suppressesInitialDefaultFocus = suppressesInitialDefaultFocus
        self.onFocusPresenceChanged = onFocusPresenceChanged
        self.onRequestDownwardContentFocus = onRequestDownwardContentFocus
        self._stateBox = State(initialValue: TopBarFocusStateBox(initialTab: selectedTab.wrappedValue))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 24) {
                HStack(spacing: Self.emblemToTabsSpacing) {
                    emblemView

                    HStack(spacing: Self.primaryTabSpacing) {
                        ForEach(MainNavigationTab.primaryTabs) { tab in
                            tabButton(for: tab, isIconOnly: false)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                }

                Spacer(minLength: 40)

                HStack(spacing: 16) {
                    ForEach(MainNavigationTab.utilityTabs) { tab in
                        tabButton(for: tab, isIconOnly: true)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, LunaTheme.horizontalGutter)
            .padding(.top, LunaTokens.Layout.safeTop)
            .padding(.bottom, 14)
            .defaultFocus(
                $focusedTab,
                suppressesInitialDefaultFocus ? nil : (selectedTab as MainNavigationTab?),
                priority: .automatic
            )
            .focusScope(topBarFocusNamespace)
            .focusSection()

            // Full-width 1920 pt bidirectional-safe focus bridges with mutually exclusive activation:
            // - Downward bridge fires when leaving top bar downward: commits any in-flight debounce tab
            //   and routes focus deterministically to the left-aligned x=90 entry target on the page.
            // - Upward bridge fires when content presses Up: returns focus straight to selectedTab.
            ZStack {
                TopBarFocusBridge(
                    isEnabled: focusedTab != nil,
                    cooldownSeconds: 0.14
                ) {
                    routeDownwardToContent()
                }

                TopBarFocusBridge(
                    isEnabled: isUpwardBridgeEnabled && focusedTab == nil,
                    cooldownSeconds: 0.12
                ) {
                    redirectFocusToSelectedTab()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 2, maxHeight: 2)
            .focusEffectDisabled(true)
        }
        .ignoresSafeArea(edges: [.top, .horizontal])
        .onChange(of: selectedTab) { _, newTab in
            stateBox.lastHighlightedTab = newTab
        }
        .onChange(of: focusedTab) { _, newFocus in
            onFocusPresenceChanged(newFocus != nil)
            if let newTab = newFocus {
                stateBox.wasBarFocused = true
                stateBox.lastHighlightedTab = newTab
            } else {
                stateBox.wasBarFocused = false
            }
        }
        .task(id: focusedTab) {
            guard let newTab = focusedTab, selectedTab != newTab else { return }
            try? await Task.sleep(nanoseconds: Self.focusDebounceNanoseconds)
            guard !Task.isCancelled, stateBox.wasBarFocused, focusedTab == newTab else { return }
            if selectedTab != newTab {
                selectedTab = newTab
            }
        }
        .task(id: activeRedirectToken) {
            guard activeRedirectToken > 0 else { return }
            let target = selectedTab
            await Task.yield()
            guard !Task.isCancelled, selectedTab == target else { return }
            if focusedTab == nil {
                focusedTab = target
            } else {
                return
            }
            for delayNs: UInt64 in [16_000_000, 44_000_000, 72_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled, selectedTab == target else { return }
                if focusedTab == nil {
                    focusedTab = target
                } else {
                    return
                }
            }
        }
        .onChange(of: focusRequestNonce) { _, _ in
            redirectFocusToSelectedTab()
        }
        .onAppear {
            stateBox.wasBarFocused = (focusedTab != nil)
            stateBox.lastHighlightedTab = focusedTab ?? selectedTab
            onFocusPresenceChanged(focusedTab != nil)
        }
        .onDisappear {
            stateBox.wasBarFocused = false
            activeRedirectToken = 0
        }
    }

    private func routeDownwardToContent() {
        activeRedirectToken = 0
        let target = focusedTab ?? stateBox.lastHighlightedTab
        if selectedTab != target {
            selectedTab = target
        }
        focusedTab = nil
        stateBox.wasBarFocused = false
        onRequestDownwardContentFocus(target)
    }

    private func redirectFocusToSelectedTab() {
        let target = selectedTab
        focusedTab = target
        stateBox.lastHighlightedTab = target
        activeRedirectToken &+= 1
    }

    @ViewBuilder
    private func tabButton(for tab: MainNavigationTab, isIconOnly: Bool) -> some View {
        TopBarTabPillButton(
            tab: tab,
            isActive: selectedTab == tab,
            isFocused: focusedTab == tab,
            isBarFocused: focusedTab != nil,
            isIconOnly: isIconOnly
        ) {
            if selectedTab != tab {
                selectedTab = tab
            }
            stateBox.lastHighlightedTab = tab
            if tab == .search {
                routeDownwardToContent()
            } else {
                focusedTab = tab
            }
        }
        .focused($focusedTab, equals: tab)
        .prefersDefaultFocus(!suppressesInitialDefaultFocus && selectedTab == tab, in: topBarFocusNamespace)
    }

    private var emblemView: some View {
        LunaCrescentMarkView(size: Self.topBarEmblemSize, color: LunaTheme.champagneLight, sculpted: true)
            .allowsHitTesting(false)
    }
}

struct TopBarTabPillButton: View {
    let tab: MainNavigationTab
    let isActive: Bool
    let isFocused: Bool
    var isBarFocused: Bool = false
    var isIconOnly: Bool = false
    let action: () -> Void

    nonisolated static let primaryTabHeight: CGFloat = 50
    nonisolated static let primaryTabHorizontalPadding: CGFloat = 22
    nonisolated static let utilityButtonSize: CGFloat = 56
    nonisolated static let utilityActiveRestingFill: Color = LunaTheme.tabFocusedTop
    nonisolated static let utilityActiveRestingIconColor: Color = LunaTheme.primaryCTARimTop
    nonisolated static let utilityActiveRestingBorderOpacity: Double = 0.34
    nonisolated static let utilityRestingIndicatorWidth: CGFloat = 18
    nonisolated static let restingIndicatorWidth: CGFloat = 28
    nonisolated static let restingIndicatorWidthRatio: CGFloat = 0.62
    nonisolated static let restingIndicatorHeight: CGFloat = 1.75
    nonisolated static let restingIndicatorBottomPadding: CGFloat = 1

    nonisolated static func restingIndicatorWidth(forTextWidth textWidth: CGFloat) -> CGFloat {
        max(18, (textWidth * restingIndicatorWidthRatio).rounded())
    }

    nonisolated static func shouldShowRestingActiveIndicator(
        isActive: Bool,
        isFocused: Bool,
        isBarFocused: Bool = false
    ) -> Bool {
        isActive && !isFocused && !isBarFocused
    }

    nonisolated static func shouldShowUtilityActiveUnderline(
        isActive: Bool,
        isFocused: Bool,
        isBarFocused: Bool = false
    ) -> Bool {
        false
    }

    nonisolated static func isUtilityActiveResting(
        isActive: Bool,
        isFocused: Bool,
        isBarFocused: Bool = false
    ) -> Bool {
        isActive && !isFocused && !isBarFocused
    }

    nonisolated static func usesSpecularFocusRim(
        isActive: Bool,
        isFocused: Bool,
        isIconOnly: Bool = false
    ) -> Bool {
        isFocused
    }

    nonisolated static func resolveTextColor(
        isActive: Bool,
        isFocused: Bool,
        isBarFocused: Bool = false,
        isIconOnly: Bool = false
    ) -> Color {
        if isIconOnly {
            if isFocused { return LunaTheme.linenPrimary }
            if isActive && !isBarFocused { return Self.utilityActiveRestingIconColor }
            return LunaTheme.sandMuted
        }
        if isFocused || (isActive && !isBarFocused) {
            return LunaTheme.linenPrimary
        }
        return LunaTheme.sandMuted
    }

    var body: some View {
        Button(action: action) {
            Group {
                if isIconOnly {
                    Image(systemName: tab.systemImage)
                        .font(LunaTheme.Font.tabIcon.weight(tab == .search ? .semibold : .medium))
                        .frame(width: Self.utilityButtonSize, height: Self.utilityButtonSize)
                } else {
                    Text(tab.title)
                        .font(LunaTheme.Font.tabTitle)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, Self.primaryTabHorizontalPadding)
                        .frame(height: Self.primaryTabHeight)
                }
            }
        }
        .buttonStyle(
            TopBarTabButtonStyle(
                isActive: isActive,
                externalFocused: isFocused,
                isBarFocused: isBarFocused,
                isIconOnly: isIconOnly
            )
        )
        .focusEffectDisabled(true)
        .accessibilityLabel(tab.title)
    }
}

private struct TopBarTabButtonStyle: ButtonStyle {
    let isActive: Bool
    let externalFocused: Bool
    let isBarFocused: Bool
    let isIconOnly: Bool

    func makeBody(configuration: Configuration) -> some View {
        TopBarTabButtonBody(
            configuration: configuration,
            isActive: isActive,
            externalFocused: externalFocused,
            isBarFocused: isBarFocused,
            isIconOnly: isIconOnly
        )
    }
}

private struct TopBarTabButtonBody: View {
    @Environment(\.isFocused) private var envFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let configuration: ButtonStyle.Configuration
    let isActive: Bool
    let externalFocused: Bool
    let isBarFocused: Bool
    let isIconOnly: Bool

    private var effectiveFocused: Bool {
        envFocused || externalFocused
    }

    var body: some View {
        let pressScale: CGFloat = (configuration.isPressed && !reduceMotion) ? 0.96 : 1.0
        let showRestingUnderline = !isIconOnly && TopBarTabPillButton.shouldShowRestingActiveIndicator(
            isActive: isActive,
            isFocused: effectiveFocused,
            isBarFocused: isBarFocused
        )
        let textColor = TopBarTabPillButton.resolveTextColor(
            isActive: isActive,
            isFocused: effectiveFocused,
            isBarFocused: isBarFocused,
            isIconOnly: isIconOnly
        )
        let dimmedInactivePrimary = (!isIconOnly && !effectiveFocused && !(isActive && !isBarFocused))

        let isUtilityActiveResting = isIconOnly && TopBarTabPillButton.isUtilityActiveResting(
            isActive: isActive,
            isFocused: effectiveFocused,
            isBarFocused: isBarFocused
        )
        let usesFocusRim = TopBarTabPillButton.usesSpecularFocusRim(
            isActive: isActive,
            isFocused: effectiveFocused,
            isIconOnly: isIconOnly
        )
        let iconTintColor: Color = effectiveFocused
            ? LunaTheme.tabFocusedTop
            : (isUtilityActiveResting ? TopBarTabPillButton.utilityActiveRestingFill : LunaTheme.secondaryRestingFill)
        let iconBorderGradient: LinearGradient = {
            if usesFocusRim {
                return LunaTheme.specularFocusRimGradient
            }
            if isUtilityActiveResting {
                return LinearGradient(
                    stops: [
                        .init(color: LunaTheme.specularRimTop.opacity(TopBarTabPillButton.utilityActiveRestingBorderOpacity), location: 0.0),
                        .init(color: LunaTheme.specularRimMid.opacity(0.24), location: 0.52),
                        .init(color: LunaTheme.specularRimBottom.opacity(0.18), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            return LunaTheme.controlRestingRimGradient
        }()
        let iconBorderWidth: CGFloat = usesFocusRim
            ? LunaTheme.controlFocusedBorderWidth
            : (isUtilityActiveResting ? 1.0 : LunaTheme.topLitBorderWidth)

        let labelView = configuration.label
            .foregroundStyle(dimmedInactivePrimary ? textColor.opacity(0.84) : textColor)
            .transaction { $0.animation = nil }

        if isIconOnly {
            labelView
                .lunaGlassSurface(
                    cornerRadius: LunaTokens.Radius.pill,
                    tintColor: iconTintColor,
                    opaqueBaseOpacity: effectiveFocused ? 0.92 : (isUtilityActiveResting ? 0.90 : 0.84),
                    specularOpacity: 0.03,
                    borderColor: nil,
                    borderGradient: iconBorderGradient,
                    borderWidth: iconBorderWidth,
                    showsShadow: false,
                    clipsContent: false
                )
                .contentShape(Circle())
                .scaleEffect(pressScale)
                .lunaTwoLayerFocusLift(isFocused: effectiveFocused, scale: LunaFocusStyle.controlScale)
                .focusEffectDisabled(true)
        } else {
            Group {
                if effectiveFocused {
                    labelView
                        .lunaGlassSurface(
                            cornerRadius: LunaTokens.Radius.pill,
                            tintColor: LunaTheme.tabFocusedTop,
                            opaqueBaseOpacity: 0.88,
                            specularOpacity: 0.03,
                            borderColor: nil,
                            borderGradient: LunaTheme.specularFocusRimGradient,
                            borderWidth: LunaTheme.controlFocusedBorderWidth,
                            showsShadow: false,
                            clipsContent: false
                        )
                } else {
                    labelView
                }
            }
            .overlay(alignment: .bottom) {
                if showRestingUnderline {
                    GeometryReader { geo in
                        let textWidth = max(16, geo.size.width - TopBarTabPillButton.primaryTabHorizontalPadding * 2)
                        let threadWidth = TopBarTabPillButton.restingIndicatorWidth(forTextWidth: textWidth)
                        Capsule()
                            .fill(LunaTheme.tabActiveThread)
                            .frame(width: threadWidth, height: TopBarTabPillButton.restingIndicatorHeight)
                            .shadow(color: LunaTheme.tabActiveThread.opacity(0.28), radius: 5, x: 0, y: 1)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, TopBarTabPillButton.restingIndicatorBottomPadding)
                    }
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Capsule())
            .scaleEffect(pressScale)
            .lunaTwoLayerFocusLift(isFocused: effectiveFocused, scale: LunaFocusStyle.controlScale)
            .focusEffectDisabled(true)
        }
    }
}

@MainActor
private struct TopBarFocusBridge: UIViewRepresentable {
    let isEnabled: Bool
    let cooldownSeconds: TimeInterval
    let onRedirect: () -> Void

    func makeUIView(context: Context) -> TopBarFocusBridgeUIView {
        let view = TopBarFocusBridgeUIView()
        view.isBridgeEnabled = isEnabled
        view.cooldownSeconds = cooldownSeconds
        view.onRedirect = onRedirect
        return view
    }

    func updateUIView(_ uiView: TopBarFocusBridgeUIView, context: Context) {
        uiView.isBridgeEnabled = isEnabled
        uiView.cooldownSeconds = cooldownSeconds
        uiView.onRedirect = onRedirect
    }
}

@MainActor
private final class TopBarFocusBridgeUIView: UIView {
    var isBridgeEnabled: Bool = false
    var cooldownSeconds: TimeInterval = 0.12
    var onRedirect: (() -> Void)?
    private var isBouncing: Bool = false
    private var redirectTask: Task<Void, Never>?
    private var cooldownTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .clear
        isOpaque = false
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            redirectTask?.cancel()
            redirectTask = nil
            cooldownTask?.cancel()
            cooldownTask = nil
            isBouncing = false
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        false
    }

    override var canBecomeFocused: Bool {
        isBridgeEnabled && !isBouncing
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        guard context.nextFocusedView === self else { return }
        isBouncing = true
        redirectTask?.cancel()
        cooldownTask?.cancel()
        redirectTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard !Task.isCancelled else { return }
            self?.onRedirect?()
        }
        let cooldownNs = UInt64(max(0, cooldownSeconds) * 1_000_000_000)
        cooldownTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: cooldownNs)
            guard !Task.isCancelled else { return }
            self?.isBouncing = false
        }
    }
}
