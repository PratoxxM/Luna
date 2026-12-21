import SwiftUI
import LunaEngine

enum SettingsCategory: String, CaseIterable, Identifiable, Sendable {
    case audioAndVideo = "audio_and_video"
    case subtitles = "subtitles"
    case advanced = "advanced"
    case system = "system"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .audioAndVideo: return LunaCopy.settingsTabAudioAndVideoTitle
        case .subtitles: return LunaCopy.settingsTabSubtitlesTitle
        case .advanced: return LunaCopy.settingsTabAdvancedTitle
        case .system: return LunaCopy.settingsTabSystemTitle
        }
    }

    var systemImage: String {
        switch self {
        case .audioAndVideo: return "tv"
        case .subtitles: return "captions.bubble"
        case .advanced: return "slider.horizontal.3"
        case .system: return "gearshape"
        }
    }
}

struct SettingsView: View {
    @Environment(AppSessionStore.self) private var sessionStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lunaSubpageVisibility) private var subpageVisibility
    @Environment(\.lunaScrollToTopNonce) private var scrollToTopNonce
    @Environment(\.lunaContentEntryFocusNonce) private var contentEntryFocusNonce
    @Environment(\.lunaHandoffDismissNonce) private var handoffDismissNonce

    let isActiveTab: Bool
    @State private var selectedCategory: SettingsCategory
    @State private var activePane: SettingsActivePane = .sidebar
    @State private var scrollPosition = ScrollPosition(edge: .top)
    @State private var cacheBytes: Int64 = 0
    @State private var cacheClearedNotice: Bool = false
    @State private var showReconnectDialog: Bool = false
    @State private var showAudioSyncSheet: Bool = false
    @State private var isEditingFallbackURL: Bool = false
    @State private var modalToken = UUID()
    @FocusState private var focus: SettingsFocusTarget?
    @Namespace private var settingsSidebarNamespace

    private var focusedCategory: SettingsCategory? {
        if case .sidebar(let cat) = focus { return cat }
        return nil
    }

    init(initialCategory: SettingsCategory = .audioAndVideo, isActiveTab: Bool = true) {
        self.isActiveTab = isActiveTab
        _selectedCategory = State(initialValue: initialCategory)
    }

    nonisolated static func shouldRevealTopBarOnUpMove(
        isActiveTab: Bool,
        directionIsUp: Bool,
        focusedCategory: SettingsCategory?
    ) -> Bool {
        guard isActiveTab, directionIsUp else { return false }
        return focusedCategory == SettingsCategory.allCases.first
    }

    nonisolated static func categoryToCommitOnRightMove(
        directionIsRight: Bool,
        focusedCategory: SettingsCategory?,
        selectedCategory: SettingsCategory
    ) -> SettingsCategory? {
        guard directionIsRight, let focusedCategory, focusedCategory != selectedCategory else {
            return nil
        }
        return focusedCategory
    }

    enum SettingsSidebarRowVisualState: Equatable, Sendable {
        case focused
        case selectedResting
        case unselected
    }

    nonisolated static let sidebarRowCornerRadius: CGFloat = LunaTheme.settingsSidebarRowRadius
    nonisolated static let sidebarSelectedRestingBorderColor: Color = LunaTheme.warmSpecular.opacity(0.08)
    nonisolated static let sidebarSelectedRestingBorderWidth: CGFloat = 0.8

    nonisolated static func sidebarRowVisualState(isFocused: Bool, isSelected: Bool) -> SettingsSidebarRowVisualState {
        if isFocused { return .focused }
        if isSelected { return .selectedResting }
        return .unselected
    }

    nonisolated static func sidebarRowUsesSpecularRim(isFocused: Bool, isSelected: Bool) -> Bool {
        _ = isSelected
        return isFocused
    }

    nonisolated static func sidebarRowFillColor(isFocused: Bool, isSelected: Bool) -> Color {
        if isFocused { return LunaTheme.controlFocusedTop }
        if isSelected { return LunaTheme.sidebarSelectedRestingFill }
        return .clear
    }

    nonisolated static func sidebarRowTextColor(isFocused: Bool, isSelected: Bool) -> Color {
        (isFocused || isSelected) ? LunaTheme.linenPrimary : LunaTheme.sandMuted
    }

    nonisolated static func sidebarRowIconColor(isFocused: Bool, isSelected: Bool) -> Color {
        if isFocused { return LunaTheme.champagneLight }
        return isSelected ? LunaTheme.primaryRestingIconColor : LunaTheme.sandMuted
    }

    var body: some View {
        let caps = LunaPlaybackEngine.displayCapabilities

        HStack(alignment: .top, spacing: 48) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(SettingsCategory.allCases) { category in
                    let isFocusable = SettingsFocusModel.isSidebarRowFocusable(
                        category: category,
                        selectedCategory: selectedCategory,
                        activePane: activePane
                    )
                    SettingsCategoryRowButton(
                        category: category,
                        isSelected: selectedCategory == category,
                        isFocusable: isFocusable,
                        focus: $focus
                    ) {
                        activePane = .sidebar
                        selectedCategory = category
                    }
                    .prefersDefaultFocus(selectedCategory == category, in: settingsSidebarNamespace)
                }
                Spacer(minLength: 0)
            }
            .frame(width: 324, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .padding(.top, 12)
            .focusScope(settingsSidebarNamespace)
            .focusSection()
            .onChange(of: focus) { _, newFocus in
                switch newFocus {
                case .detail:
                    if activePane != .detail {
                        activePane = .detail
                    }
                case .sidebar:
                    let nextCat = SettingsFocusModel.nextSelectedCategory(
                        current: selectedCategory,
                        focused: newFocus,
                        activePane: activePane
                    )
                    if nextCat != selectedCategory {
                        selectedCategory = nextCat
                    }
                    if activePane != .sidebar {
                        activePane = .sidebar
                    }
                case nil:
                    break
                }
            }
            .onMoveCommand { direction in
                if direction == .right,
                   let target = SettingsFocusModel.targetOnMoveRightFromSidebar(
                       focused: focus,
                       selectedCategory: selectedCategory
                   ) {
                    if case .sidebar(let cat) = focus, cat != selectedCategory {
                        selectedCategory = cat
                    }
                    activePane = .detail
                    focus = target
                    return
                }
                guard Self.shouldRevealTopBarOnUpMove(
                    isActiveTab: isActiveTab,
                    directionIsUp: direction == .up,
                    focusedCategory: focusedCategory
                ) else { return }
                subpageVisibility.revealTopBar()
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: LunaTokens.Layout.sectionGap) {
                    selectedCategoryPanel(caps: caps)
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.top, 12)
                .padding(.bottom, 84)
            }
            .scrollPosition($scrollPosition)
            .scrollClipDisabled()
            .contentMargins(.zero, for: .scrollContent)
            .lunaRootScrollTopBarTracking(tab: .settings)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .focusSection()
            .onMoveCommand { direction in
                if direction == .left,
                   let target = SettingsFocusModel.targetOnMoveLeftFromDetail(
                       focused: focus,
                       selectedCategory: selectedCategory,
                       isEditingInlineField: isEditingFallbackURL
                   ) {
                    activePane = .sidebar
                    focus = target
                }
            }
            .onExitCommand(perform: (activePane == .detail && !isEditingFallbackURL) ? {
                activePane = .sidebar
                focus = SettingsFocusModel.targetOnExitFromDetail(selectedCategory: selectedCategory)
            } : nil)
            .onChange(of: selectedCategory) { _, _ in
                isEditingFallbackURL = false
                scrollPosition.scrollTo(edge: .top)
            }
            .onChange(of: scrollToTopNonce) { _, _ in
                guard isActiveTab else { return }
                withAnimation(LunaFocusStyle.calmEaseOut(duration: 0.22, reduceMotion: reduceMotion)) {
                    scrollPosition.scrollTo(edge: .top)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.top, LunaTokens.Layout.contentTop)
        .padding(.horizontal, LunaTheme.horizontalGutter)
        .ignoresSafeArea()
        .fullScreenCover(isPresented: $showReconnectDialog) {
            SettingsReconnectSheetView(
                onPairAgain: {
                    showReconnectDialog = false
                    sessionStore.unpairDevice()
                },
                onResetAll: {
                    showReconnectDialog = false
                    sessionStore.resetAllConnectionSettings()
                },
                onCancel: {
                    showReconnectDialog = false
                }
            )
            .preferredColorScheme(.dark)
            .presentationBackground(.clear)
        }
        .fullScreenCover(isPresented: $showAudioSyncSheet) {
            SettingsAudioSyncSheetView {
                showAudioSyncSheet = false
                focus = .detail(.audioSync)
            }
            .environment(sessionStore.comfort)
            .preferredColorScheme(.dark)
            .presentationBackground(.clear)
        }
        .task(id: isActiveTab) {
            guard isActiveTab else { return }
            await refreshCacheMetricsAsync()
            await sessionStore.refreshProfileFromServer()
        }
        .onChange(of: handoffDismissNonce) { _, _ in
            showReconnectDialog = false
            showAudioSyncSheet = false
        }
        .onChange(of: showReconnectDialog || showAudioSyncSheet) { _, isShowingModal in
            if isShowingModal {
                subpageVisibility.enterModal(modalToken)
            } else {
                subpageVisibility.leaveModal(modalToken)
            }
        }
        .lunaEntryFocusTarget(
            nonce: contentEntryFocusNonce,
            isActive: isActiveTab,
            focus: $focus,
            target: { .sidebar(selectedCategory) },
            onTrigger: { activePane = .sidebar }
        )
        .onDisappear {
            if !showReconnectDialog && !showAudioSyncSheet {
                subpageVisibility.leaveModal(modalToken)
            }
        }
    }

    @ViewBuilder
    private func selectedCategoryPanel(caps: LunaDisplayCapabilities) -> some View {
        switch selectedCategory {
        case .audioAndVideo:
            SettingsAudioVideoSectionView(caps: caps, focus: $focus)
        case .subtitles:
            SettingsSubtitlesSectionView(
                caps: caps,
                activeRoomName: sessionStore.roomName,
                activeHardwareProfile: sessionStore.hardwareProfile,
                focus: $focus
            )
        case .advanced:
            SettingsAdvancedSectionView(
                caps: caps,
                focus: $focus,
                onOpenAudioSyncSheet: { showAudioSyncSheet = true }
            )
        case .system:
            SettingsServerDiagnosticsSectionView(
                cacheBytes: cacheBytes,
                cacheClearedNotice: $cacheClearedNotice,
                showReconnectDialog: $showReconnectDialog,
                focus: $focus,
                onEditingFallbackChanged: { isEditingFallbackURL = $0 },
                onRefreshCacheMetrics: refreshCacheMetricsAsync
            )
        }
    }

    private func refreshCacheMetricsAsync() async {
        async let swr = DiskSWRStore.diskUsageBytesAsync()
        async let img = ArtworkPipeline.diskUsageBytesAsync()
        cacheBytes = await (swr + img)
    }
}

private struct SettingsCategoryRowButton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let category: SettingsCategory
    let isSelected: Bool
    let isFocusable: Bool
    var focus: FocusState<SettingsFocusTarget?>.Binding
    let action: () -> Void

    private var isFocused: Bool {
        focus.wrappedValue == .sidebar(category)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SettingsView.sidebarRowCornerRadius, style: .continuous)
        let rowContent = HStack(spacing: 14) {
            Image(systemName: category.systemImage)
                .font(LunaTheme.Font.pillIcon)
                .foregroundStyle(SettingsView.sidebarRowIconColor(isFocused: isFocused, isSelected: isSelected))
                .frame(width: 28, alignment: .center)

            Text(category.title)
                .font(LunaTheme.Font.cardTitle.weight(isSelected || isFocused ? .semibold : .medium))
                .foregroundStyle(SettingsView.sidebarRowTextColor(isFocused: isFocused, isSelected: isSelected))
                .lineLimit(1)

            Spacer(minLength: 8)
        }
        .padding(.horizontal, LunaTokens.Layout.listRowPadX)
        .padding(.vertical, 16)
        .background {
            if isFocused {
                shape.fill(LunaTheme.primaryCTAFocusedMahoganyGradient)
            } else if isSelected {
                shape.fill(LunaTheme.sidebarSelectedRestingFill)
            } else {
                shape.fill(Color.clear)
            }
        }
        .overlay {
            if isFocused {
                shape
                    .strokeBorder(
                        LunaTheme.primaryCTAFocusedRimGradient,
                        lineWidth: 1.5
                    )
                    .allowsHitTesting(false)
            } else if isSelected {
                shape
                    .strokeBorder(
                        SettingsView.sidebarSelectedRestingBorderColor,
                        lineWidth: SettingsView.sidebarSelectedRestingBorderWidth
                    )
                    .allowsHitTesting(false)
            }
        }
        .contentShape(shape)
        .shadow(
            color: isFocused ? Color.black.opacity(0.62) : .clear,
            radius: isFocused ? 20 : 0,
            x: 0,
            y: isFocused ? 10 : 0
        )
        .shadow(
            color: isFocused ? LunaTheme.cardFocusHaloColor.opacity(0.20) : .clear,
            radius: 22,
            x: 0,
            y: 8
        )
        .scaleEffect(reduceMotion ? 1.0 : (isFocused ? LunaSelectableRow.focusedScale : 1.0))
        .animation(LunaFocusStyle.spring(reduceMotion: reduceMotion), value: isFocused)

        if isFocusable {
            Button(action: action) {
                rowContent
            }
            .lunaChromelessButton(shape)
            .focused(focus, equals: .sidebar(category))
        } else {
            rowContent
                .accessibilityLabel(category.title)
        }
    }
}

struct SettingsSectionPanel<Content: View>: View {
    nonisolated static var headerFont: SwiftUI.Font { LunaTheme.Font.sectionSerif }

    let title: String
    var headerSpacing: CGFloat = 14
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: headerSpacing) {
            Text(title)
                .font(Self.headerFont)
                .foregroundStyle(LunaTheme.linenPrimary)
                .lineLimit(1)
                .padding(.leading, 4)

            LunaListGroup {
                content()
            }
        }
    }
}

private struct SettingsReconnectSheetView: View {
    private enum ReconnectActionFocus: Hashable {
        case pairAgain
        case resetAll
        case cancel
    }

    let onPairAgain: () -> Void
    let onResetAll: () -> Void
    let onCancel: () -> Void

    @FocusState private var focusedAction: ReconnectActionFocus?
    @Namespace private var reconnectFocusNamespace

    var body: some View {
        LunaSheetContainer(
            title: "Koble til LunaCore på nytt?",
            titleUsesSerif: true,
            subtitle: "System og tilkobling",
            width: .narrow,
            onClose: onCancel
        ) {
            VStack(alignment: .leading, spacing: 20) {
                Text("Velg om du vil pare denne Apple TV-en på nytt med samme server, eller nullstille både serveradresse og tilkobling.")
                    .font(LunaTheme.Font.body)
                    .foregroundStyle(LunaTheme.moonlight)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 12) {
                    LunaPillButton("Avbryt", prominence: .glassPill) {
                        onCancel()
                    }
                    .focused($focusedAction, equals: .cancel)
                    .prefersDefaultFocus(true, in: reconnectFocusNamespace)

                    LunaPillButton(
                        "Par TV på nytt (behold serveradresse)",
                        systemImage: "arrow.triangle.2.circlepath",
                        prominence: .glassPill,
                        accent: .amber
                    ) {
                        onPairAgain()
                    }
                    .focused($focusedAction, equals: .pairAgain)

                    LunaPillButton(
                        "Nullstill alt og bytt server",
                        systemImage: "trash",
                        prominence: .glassPill,
                        accent: .amber
                    ) {
                        onResetAll()
                    }
                    .focused($focusedAction, equals: .resetAll)
                }
                .padding(.top, 4)
            }
            .defaultFocus($focusedAction, .cancel, priority: .userInitiated)
            .focusScope(reconnectFocusNamespace)
            .onAppear {
                focusedAction = .cancel
            }
        }
    }
}

struct SettingsToggleRowButton: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var externalIsFocused: Bool? = nil

    var body: some View {
        LunaListRow(
            title: title,
            subtitle: subtitle,
            trailingToggleState: isOn,
            externalIsFocused: externalIsFocused
        ) {
            isOn.toggle()
        }
    }
}
