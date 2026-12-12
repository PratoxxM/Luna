import SwiftUI

private struct LunaSubpageVisibilitySinkKey: EnvironmentKey {
    static let defaultValue: LunaSubpageVisibilitySink = .noop
}

private struct LunaScrollToTopNonceKey: EnvironmentKey {
    static let defaultValue: Int = 0
}

private struct LunaContentEntryFocusNonceKey: EnvironmentKey {
    static let defaultValue: Int = 0
}

private struct LunaHandoffDismissNonceKey: EnvironmentKey {
    static let defaultValue: Int = 0
}

private struct LunaSearchTopBarRevealedKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var lunaSubpageVisibility: LunaSubpageVisibilitySink {
        get { self[LunaSubpageVisibilitySinkKey.self] }
        set { self[LunaSubpageVisibilitySinkKey.self] = newValue }
    }

    var lunaScrollToTopNonce: Int {
        get { self[LunaScrollToTopNonceKey.self] }
        set { self[LunaScrollToTopNonceKey.self] = newValue }
    }

    var lunaContentEntryFocusNonce: Int {
        get { self[LunaContentEntryFocusNonceKey.self] }
        set { self[LunaContentEntryFocusNonceKey.self] = newValue }
    }

    var lunaHandoffDismissNonce: Int {
        get { self[LunaHandoffDismissNonceKey.self] }
        set { self[LunaHandoffDismissNonceKey.self] = newValue }
    }

    var lunaSearchTopBarRevealed: Bool {
        get { self[LunaSearchTopBarRevealedKey.self] }
        set { self[LunaSearchTopBarRevealedKey.self] = newValue }
    }
}

extension View {
    func lunaRootScrollTopBarTracking(tab: MainNavigationTab) -> some View {
        modifier(LunaRootScrollTopBarModifier(tab: tab))
    }
}

private struct LunaRootScrollTopBarModifier: ViewModifier {
    @Environment(\.lunaSubpageVisibility) private var visibilitySink
    let tab: MainNavigationTab

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: ScrollTopSample.self) { geo in
            ScrollTopSample.capture(scrolledOffsetY: Double(geo.contentOffset.y + geo.contentInsets.top))
        } action: { oldSample, newSample in
            visibilitySink.reportScrollSample(oldSample, newSample, tab)
        }
    }
}
