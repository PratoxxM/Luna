import Foundation

enum SettingsDetailRowID: Hashable, Sendable {
    // Audio & Video
    case roomProfile
    case audioMode
    case autoPlayNext
    case skipStep
    case hideSpoilers
    // Subtitles
    case hdrSubtitlePreset
    case subtitleFontSize
    case subtitleBoxOpacity
    case subtitlePlacement
    case smartNordicRule
    case visionOCR
    // Advanced
    case menuDisplayMode
    case lowResUpscaleMode
    case dualLayerOverride
    case speakerLayoutOverride
    case audioSync
    case showNerdHUD
    // System
    case fallbackServerURL
    case clearCache
    case reconnect
}

enum SettingsActivePane: Equatable, Sendable {
    case sidebar
    case detail
}

enum SettingsFocusTarget: Hashable, Sendable {
    case sidebar(SettingsCategory)
    case detail(SettingsDetailRowID)
}

enum SettingsFocusModel {
    nonisolated static func isSidebarRowFocusable(
        category: SettingsCategory,
        selectedCategory: SettingsCategory,
        activePane: SettingsActivePane
    ) -> Bool {
        activePane == .sidebar || category == selectedCategory
    }

    nonisolated static func nextSelectedCategory(
        current: SettingsCategory,
        focused: SettingsFocusTarget?,
        activePane: SettingsActivePane
    ) -> SettingsCategory {
        guard activePane == .sidebar, case .sidebar(let cat) = focused else {
            return current
        }
        return cat
    }

    nonisolated static func targetOnExitFromDetail(
        selectedCategory: SettingsCategory
    ) -> SettingsFocusTarget {
        .sidebar(selectedCategory)
    }

    nonisolated static func firstDetailRow(for category: SettingsCategory) -> SettingsDetailRowID {
        switch category {
        case .audioAndVideo:
            return .roomProfile
        case .subtitles:
            return .hdrSubtitlePreset
        case .advanced:
            return .menuDisplayMode
        case .system:
            return .fallbackServerURL
        }
    }

    /// Right from the sidebar returns to the row last used in that category, else its first row.
    nonisolated static func targetOnMoveRightFromSidebar(
        focused: SettingsFocusTarget?,
        rememberedRows: [SettingsCategory: SettingsDetailRowID] = [:]
    ) -> SettingsFocusTarget? {
        guard case .sidebar(let cat) = focused else { return nil }
        return .detail(rememberedRows[cat] ?? firstDetailRow(for: cat))
    }

    nonisolated static func targetOnMoveLeftFromDetail(
        focused: SettingsFocusTarget?,
        selectedCategory: SettingsCategory,
        isEditingInlineField: Bool = false
    ) -> SettingsFocusTarget? {
        guard !isEditingInlineField, case .detail = focused else { return nil }
        return .sidebar(selectedCategory)
    }

    nonisolated static func nextCycleValue<Value: Equatable>(
        current: Value,
        in options: [Value]
    ) -> Value {
        guard !options.isEmpty else { return current }
        guard let idx = options.firstIndex(of: current) else { return options[0] }
        return options[(idx + 1) % options.count]
    }
}
