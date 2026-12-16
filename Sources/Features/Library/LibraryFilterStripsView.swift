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
        HStack(alignment: .center, spacing: 24) {
            HStack(spacing: 12) {
                ForEach(LibraryFilterSection.allCases) { section in
                    let isSelected = viewModel.activeSection == section
                    Button {
                        viewModel.didApplyInitialSectionFallback = true
                        guard viewModel.activeSection != section else { return }
                        viewModel.activeSection = section
                    } label: {
                        Text(section.label)
                            .font(LunaTheme.Font.compactPillLabel)
                            .lineLimit(1)
                    }
                    .buttonStyle(LunaFilterPillButtonStyle(isSelected: isSelected))
                    .focusEffectDisabled(true)
                    .focused($focusedControl, equals: .section(section))
                    .prefersDefaultFocus(lastFocusedControl == .section(section), in: headerFocusNamespace)
                    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                }
            }
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 24)

            HStack(spacing: 12) {
                Button {
                    viewModel.hideWatched.toggle()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: viewModel.hideWatched ? "eye.slash.fill" : "eye.slash")
                            .font(LunaTheme.Font.pillIcon)
                        Text(LunaCopy.libraryHideWatchedLabel)
                            .font(LunaTheme.Font.compactPillLabel)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(LunaFilterPillButtonStyle(isSelected: viewModel.hideWatched))
                .focusEffectDisabled(true)
                .focused($focusedControl, equals: .hideWatched)
                .prefersDefaultFocus(lastFocusedControl == .hideWatched, in: headerFocusNamespace)
                .accessibilityAddTraits(viewModel.hideWatched ? [.isSelected] : [])

                Button {
                    onOpenSortSheet()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(LunaTheme.Font.pillIcon)
                        Text(viewModel.activeSortOption.label)
                            .font(LunaTheme.Font.compactPillLabel)
                            .lineLimit(1)
                    }
                }
                .buttonStyle(LunaFilterPillButtonStyle(isSelected: viewModel.activeSortOption != .recent))
                .focusEffectDisabled(true)
                .focused($focusedControl, equals: .sort)
                .prefersDefaultFocus(lastFocusedControl == .sort, in: headerFocusNamespace)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, LunaTheme.horizontalGutter)
        .padding(.vertical, 8)
        .focusScope(headerFocusNamespace)
        .focusSection()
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
