import SwiftUI

struct LibraryFilterStripsView: View {
    private enum HeaderControlFocus: Hashable {
        case section(LibraryFilterSection)
        case hideWatched
        case sort
    }

    @Environment(\.lunaSubpageVisibility) private var subpageVisibility

    @Bindable var viewModel: LibraryViewModel
    let entryFocusNonce: Int
    let sortRestoreFocusNonce: Int
    let isEntryActive: Bool
    var onFocusPresenceChanged: @MainActor (Bool) -> Void = { _ in }
    let onScrollToTop: @MainActor () -> Void
    let onOpenSortSheet: @MainActor () -> Void
    let onFocusGridContent: @MainActor () -> Void

    @State private var lastFocusedControl: HeaderControlFocus = .section(.all)
    @FocusState private var focusedControl: HeaderControlFocus?
    @Namespace private var headerFocusNamespace

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: 24) {
                HStack(spacing: 24) {
                    ForEach(LibraryFilterSection.allCases) { section in
                        LunaUnderlineTabButton(
                            title: section.label,
                            isActive: viewModel.activeSection == section
                        ) {
                            viewModel.didApplyInitialSectionFallback = true
                            guard viewModel.activeSection != section else { return }
                            viewModel.activeSection = section
                        }
                        .focused($focusedControl, equals: .section(section))
                        .prefersDefaultFocus(lastFocusedControl == .section(section), in: headerFocusNamespace)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 24)

                HStack(spacing: 12) {
                    LunaPillButton(
                        LunaCopy.libraryHideWatchedLabel,
                        systemImage: viewModel.hideWatched ? "eye.slash.fill" : "eye.slash",
                        isSelected: viewModel.hideWatched,
                        emphasizedSelection: true,
                        prominence: .glassPill,
                        size: .compact
                    ) {
                        viewModel.hideWatched.toggle()
                    }
                    .focused($focusedControl, equals: .hideWatched)
                    .prefersDefaultFocus(lastFocusedControl == .hideWatched, in: headerFocusNamespace)

                    LunaPillButton(
                        viewModel.activeSortOption.label,
                        systemImage: "arrow.up.arrow.down",
                        isSelected: viewModel.activeSortOption != .recent,
                        prominence: .glassPill,
                        size: .compact
                    ) {
                        onOpenSortSheet()
                    }
                    .focused($focusedControl, equals: .sort)
                    .prefersDefaultFocus(lastFocusedControl == .sort, in: headerFocusNamespace)
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.bottom, 8)
            }
            .padding(.horizontal, LunaTheme.horizontalGutter)
            .focusScope(headerFocusNamespace)
            .focusSection()

            Rectangle()
                .fill(LunaTheme.warmBorderSubtle)
                .frame(height: 1)
                .padding(.horizontal, LunaTheme.horizontalGutter)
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
