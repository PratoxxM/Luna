import SwiftUI

struct LibraryFilterStripsView: View {
    private enum HeaderControlFocus: Hashable {
        case section(LibraryFilterSection)
        case hideWatched
        case sort
    }

    @Environment(\.lunaSubpageVisibility) private var subpageVisibility

    @Bindable var viewModel: LibraryViewModel
    var resultCountText: String? = nil
    let entryFocusNonce: Int
    let sortRestoreFocusNonce: Int
    var filterRestoreFocusNonce: Int = 0
    let isEntryActive: Bool
    var onFocusPresenceChanged: @MainActor (Bool) -> Void = { _ in }
    let onScrollToTop: @MainActor () -> Void
    let onOpenSortSheet: @MainActor () -> Void
    let onFocusGridContent: @MainActor () -> Void

    @State private var lastFocusedControl: HeaderControlFocus = .section(.all)
    @FocusState private var focusedControl: HeaderControlFocus?
    @Namespace private var headerFocusNamespace

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 24) {
            LunaFilterSegmentedRail(
                options: LibraryFilterSection.allCases.map {
                    LunaSegmentedOption($0, title: $0.label)
                },
                selection: viewModel.activeSection,
                focused: $focusedControl,
                focusValue: { .section($0) },
                defaultFocusValue: lastFocusedControl,
                focusNamespace: headerFocusNamespace
            ) { section in
                viewModel.didApplyInitialSectionFallback = true
                guard viewModel.activeSection != section else { return }
                viewModel.activeSection = section
            }
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 24)

            HStack(spacing: 12) {
                LunaFilterHideWatchedButton(isActive: viewModel.hideWatched) {
                    viewModel.hideWatched.toggle()
                }
                .focused($focusedControl, equals: .hideWatched)
                .prefersDefaultFocus(lastFocusedControl == .hideWatched, in: headerFocusNamespace)

                LunaFilterSortTriggerButton(
                    label: viewModel.activeSortOption.label,
                    isActive: viewModel.activeSortOption != .recent,
                    action: onOpenSortSheet
                )
                .focused($focusedControl, equals: .sort)
                .prefersDefaultFocus(lastFocusedControl == .sort, in: headerFocusNamespace)

                if let resultCountText, !resultCountText.isEmpty {
                    LunaFilterResultCountLabel(text: resultCountText)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, LunaTheme.horizontalGutter)
        .padding(.vertical, 8)
        .defaultFocus($focusedControl, lastFocusedControl, priority: .automatic)
        .focusScope(headerFocusNamespace)
        .focusSection()

        #if os(tvOS)
        LunaDirectionalFocusBridge(
            isEnabled: focusedControl == nil,
            cooldownSeconds: 0.12
        ) {
            focusedControl = lastFocusedControl
            onScrollToTop()
        }
        .frame(maxWidth: .infinity, minHeight: 6, maxHeight: 6)
        .focusEffectDisabled(true)
        #endif
        }
        .onAppear {
            if focusedControl == nil {
                lastFocusedControl = .section(viewModel.activeSection)
            }
        }
        .onChange(of: viewModel.activeSection) { _, newSection in
            if focusedControl == nil {
                lastFocusedControl = .section(newSection)
            }
        }
        .onChange(of: focusedControl) { _, newValue in
            if let newValue {
                lastFocusedControl = newValue
            }
            onFocusPresenceChanged(newValue != nil)
        }
        .lunaEntryFocusTarget(
            nonce: entryFocusNonce,
            isActive: isEntryActive,
            focus: $focusedControl,
            target: { .section(viewModel.activeSection) },
            onTrigger: onScrollToTop
        )
        .lunaEntryFocusTarget(
            nonce: sortRestoreFocusNonce,
            isActive: isEntryActive,
            triggerOnInitialNonZeroNonce: false,
            focus: $focusedControl,
            target: { .sort },
            onTrigger: nil
        )
        .lunaEntryFocusTarget(
            nonce: filterRestoreFocusNonce,
            isActive: isEntryActive,
            triggerOnInitialNonZeroNonce: false,
            focus: $focusedControl,
            target: { lastFocusedControl },
            onTrigger: onScrollToTop
        )
        .onMoveCommand { direction in
            if direction == .down {
                onFocusGridContent()
            } else if direction == .up, isEntryActive {
                onScrollToTop()
                subpageVisibility.revealTopBar()
            }
        }
    }
}
