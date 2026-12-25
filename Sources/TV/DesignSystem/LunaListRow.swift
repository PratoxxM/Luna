import SwiftUI

/// Canonical sentence-case section header with optional editorial serif styling and muted trailing metadata or action.
struct LunaSectionHeader<Trailing: View>: View {
    let title: String
    let metaText: String?
    let usesSerif: Bool
    @ViewBuilder let trailing: () -> Trailing

    init(
        title: String,
        metaText: String? = nil,
        usesSerif: Bool = false,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.title = title
        self.metaText = metaText
        self.usesSerif = usesSerif
        self.trailing = trailing
    }

    nonisolated static func resolveTitleFont(usesSerif: Bool) -> SwiftUI.Font {
        usesSerif ? LunaTheme.Font.sectionSerif : LunaTheme.Font.sectionTitle
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title)
                .font(Self.resolveTitleFont(usesSerif: usesSerif))
                .foregroundStyle(LunaTheme.linenPrimary)
                .lineLimit(1)

            Spacer(minLength: 16)

            if let metaText, !metaText.isEmpty {
                Text(metaText)
                    .font(LunaTheme.Font.subtitle.monospacedDigit())
                    .foregroundStyle(LunaTheme.sandMuted)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            trailing()
        }
    }
}

extension LunaSectionHeader where Trailing == EmptyView {
    init(title: String, metaText: String? = nil, usesSerif: Bool = false) {
        self.init(title: title, metaText: metaText, usesSerif: usesSerif) {
            EmptyView()
        }
    }
}

/// Tier 1 warm glass card container for grouped Settings panels, or a frameless vertical stack
/// (`showsSurface: false`) when embedded inside a sheet/popover.
struct LunaListGroup<Content: View>: View {
    let showsSurface: Bool
    @ViewBuilder let content: () -> Content

    init(showsSurface: Bool = true, @ViewBuilder content: @escaping () -> Content) {
        self.showsSurface = showsSurface
        self.content = content
    }

    var body: some View {
        let stack = VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        if showsSurface {
            stack.lunaGlassSurface(
                cornerRadius: LunaTokens.Radius.card,
                tintColor: LunaTheme.surfacePanel,
                opaqueBaseOpacity: 0.86,
                specularOpacity: 0.025,
                borderColor: nil,
                borderGradient: LunaTheme.settingsGroupRimGradient,
                borderWidth: 0.9,
                showsShadow: true
            )
        } else {
            stack
        }
    }
}

/// Subtle `1 pt` warm ivory divider (`linenPrimary @ 6%`) between rows inside `LunaListGroup`.
struct LunaListDivider: View {
    init() {}

    var body: some View {
        Rectangle()
            .fill(LunaTheme.rowSeparator.opacity(0.75))
            .frame(height: 1)
            .padding(.horizontal, LunaTokens.Layout.listRowPadX)
    }
}

/// Read-only key/value row inside a `LunaListGroup` or `LunaSheetContainer`.
struct LunaInfoRow: View {
    let title: String
    let value: String
    let compact: Bool

    init(title: String, value: String, compact: Bool = false) {
        self.title = title
        self.value = value
        self.compact = compact
    }

    var body: some View {
        HStack(spacing: 16) {
            Text(title)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.sandMuted.opacity(0.75))
            Spacer(minLength: 16)
            Text(value)
                .font(LunaTheme.Font.subtitle.monospacedDigit())
                .foregroundStyle(LunaTheme.linenPrimary.opacity(0.86))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, LunaTokens.Layout.listRowPadX)
        .padding(.vertical, compact ? 10 : 14)
        .frame(minHeight: compact ? 50 : 60)
    }
}

/// Non-interactive container row pairing a title (and optional 1-line data subtitle or custom subtitle badges) with inline controls.
struct LunaControlRow<Controls: View, SubtitleContent: View>: View {
    let title: String
    let subtitle: String?
    let axis: Axis
    let subtitleLineLimit: Int
    @ViewBuilder let controls: () -> Controls
    @ViewBuilder let subtitleContent: () -> SubtitleContent

    init(
        title: String,
        subtitle: String? = nil,
        axis: Axis = .horizontal,
        subtitleLineLimit: Int = 1,
        @ViewBuilder controls: @escaping () -> Controls,
        @ViewBuilder subtitleContent: @escaping () -> SubtitleContent
    ) {
        self.title = title
        self.subtitle = subtitle
        self.axis = axis
        self.subtitleLineLimit = subtitleLineLimit
        self.controls = controls
        self.subtitleContent = subtitleContent
    }

    private var labelBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .accessibilityLabel(EpisodeTitleFormatter.spoken(title))
                .font(LunaTheme.Font.cardTitle)
                .foregroundStyle(LunaTheme.linenPrimary)
                .fixedSize(horizontal: false, vertical: true)

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.sandMuted.opacity(0.72))
                    .lineLimit(subtitleLineLimit)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: subtitleLineLimit > 1)
            }

            subtitleContent()
        }
    }

    var body: some View {
        Group {
            if axis == .horizontal {
                HStack(alignment: .center, spacing: 20) {
                    labelBlock
                        .frame(minWidth: 260, maxWidth: .infinity, alignment: .leading)

                    controls()
                        .fixedSize(horizontal: true, vertical: false)
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    labelBlock
                        .frame(maxWidth: .infinity, alignment: .leading)

                    controls()
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .padding(.horizontal, LunaTokens.Layout.listRowPadX)
        .padding(.vertical, LunaTokens.Layout.listRowPadY)
        .frame(minHeight: LunaTokens.Layout.listRowMinH)
        .focusSection()
    }
}

extension LunaControlRow where SubtitleContent == EmptyView {
    init(
        title: String,
        subtitle: String? = nil,
        axis: Axis = .horizontal,
        subtitleLineLimit: Int = 1,
        @ViewBuilder controls: @escaping () -> Controls
    ) {
        self.init(
            title: title,
            subtitle: subtitle,
            axis: axis,
            subtitleLineLimit: subtitleLineLimit,
            controls: controls
        ) {
            EmptyView()
        }
    }
}

struct LunaQuickPanelSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(LunaTheme.Font.caption.weight(.semibold))
            .foregroundStyle(LunaTheme.sandMuted.opacity(0.72))
            .lineLimit(1)
            .padding(.horizontal, LunaTokens.Layout.listRowPadX)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }
}

/// Canonical interactive row (`minH 72`, `1.015×` lift, rounded `12 pt` mahogany/espresso card
/// `#2C2219` -> `#1F1812` or `#31201A` -> `#1E1410` with directional specular rim on focus, zero leading bar;
/// `champagneLight @ 7%` + `✓` when selected unfocused).
struct LunaListRow: View {
    let title: String
    let subtitle: String?
    let leadingSystemImage: String?
    let trailingText: String?
    let trailingTextProminent: Bool
    let trailingToggleState: Bool?
    let isSelected: Bool
    let showsChevron: Bool
    let isDestructive: Bool
    let dimUnfocusedTitle: Bool
    let externalIsFocused: Bool?
    let compactVertical: Bool
    let action: () -> Void

    @FocusState private var isDirectFocused: Bool

    init(
        title: String,
        subtitle: String? = nil,
        leadingSystemImage: String? = nil,
        trailingText: String? = nil,
        trailingTextProminent: Bool = false,
        trailingToggleState: Bool? = nil,
        isSelected: Bool = false,
        showsChevron: Bool = false,
        isDestructive: Bool = false,
        dimUnfocusedTitle: Bool = false,
        externalIsFocused: Bool? = nil,
        compactVertical: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.leadingSystemImage = leadingSystemImage
        self.trailingText = trailingText
        self.trailingTextProminent = trailingTextProminent
        self.trailingToggleState = trailingToggleState
        self.isSelected = isSelected
        self.showsChevron = showsChevron
        self.isDestructive = isDestructive
        self.dimUnfocusedTitle = dimUnfocusedTitle
        self.externalIsFocused = externalIsFocused
        self.compactVertical = compactVertical
        self.action = action
    }

    nonisolated static func resolveLeadingIconColor(
        isDestructive: Bool,
        isFocused: Bool
    ) -> Color {
        if isDestructive { return LunaTheme.terracottaAlert }
        return isFocused ? LunaTheme.linenPrimary : LunaTheme.sandMuted
    }

    nonisolated static func resolveTitleColor(
        isDestructive: Bool,
        dimUnfocusedTitle: Bool,
        isFocused: Bool,
        isSelected: Bool
    ) -> Color {
        if isDestructive { return LunaTheme.terracottaAlert }
        if dimUnfocusedTitle && !isFocused && !isSelected {
            return LunaTheme.sandMuted
        }
        return LunaTheme.linenPrimary
    }

    nonisolated static func resolveTrailingColor(
        trailingTextProminent: Bool,
        isDestructive: Bool,
        isFocused: Bool
    ) -> Color {
        if trailingTextProminent {
            return isDestructive ? LunaTheme.terracottaAlert : LunaTheme.linenPrimary
        }
        return isFocused ? LunaTheme.sandMuted : LunaTheme.sandMuted.opacity(0.72)
    }

    var body: some View {
        Button(action: action) {
            LunaListRowLabel(
                title: title,
                subtitle: subtitle,
                leadingSystemImage: leadingSystemImage,
                trailingText: trailingText,
                trailingTextProminent: trailingTextProminent,
                trailingToggleState: trailingToggleState,
                isSelected: isSelected,
                showsChevron: showsChevron,
                isDestructive: isDestructive,
                dimUnfocusedTitle: dimUnfocusedTitle,
                externalIsFocused: externalIsFocused,
                directFocused: isDirectFocused,
                compactVertical: compactVertical
            )
        }
        .lunaChromelessButton(RoundedRectangle(cornerRadius: LunaTheme.modalRowRadius, style: .continuous))
        .focused($isDirectFocused)
    }
}

private struct LunaListRowLabel: View {
    @Environment(\.isFocused) private var envFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let title: String
    let subtitle: String?
    let leadingSystemImage: String?
    let trailingText: String?
    let trailingTextProminent: Bool
    let trailingToggleState: Bool?
    let isSelected: Bool
    let showsChevron: Bool
    let isDestructive: Bool
    let dimUnfocusedTitle: Bool
    let externalIsFocused: Bool?
    let directFocused: Bool
    let compactVertical: Bool

    private var effectiveFocused: Bool {
        externalIsFocused ?? (envFocused || directFocused)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: LunaTheme.modalRowRadius, style: .continuous)
        let accentColor = isDestructive ? LunaTheme.terracottaAlert : LunaTheme.champagneLight
        let glowTint = isDestructive ? LunaTheme.terracottaAlert : LunaTheme.focusUnderGlowColor

        HStack(spacing: 16) {
            if let leadingSystemImage {
                Image(systemName: leadingSystemImage)
                    .font(LunaTheme.Font.listRowIcon)
                    .foregroundStyle(
                        LunaListRow.resolveLeadingIconColor(
                            isDestructive: isDestructive,
                            isFocused: effectiveFocused
                        )
                    )
                    .frame(width: 28, alignment: .center)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(LunaTheme.Font.cardTitle)
                    .foregroundStyle(titleColor)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(effectiveFocused ? LunaTheme.sandMuted : LunaTheme.sandMuted.opacity(0.70))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let trailingToggleState {
                LunaRecessedToggleWell(isOn: trailingToggleState, isFocused: effectiveFocused)
            } else {
                let hasTrailingText = (trailingText?.isEmpty == false)
                if hasTrailingText || isSelected {
                    HStack(spacing: 10) {
                        if let trailingText, !trailingText.isEmpty {
                            Text(trailingText)
                                .font(
                                    trailingTextProminent
                                        ? LunaTheme.Font.caption.bold()
                                        : LunaTheme.Font.subtitle.monospacedDigit()
                                )
                                .foregroundStyle(trailingColor)
                                .lineLimit(1)
                                .fixedSize()
                        }
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(LunaTheme.Font.listRowIcon)
                                .foregroundStyle(accentColor)
                                .fixedSize()
                        }
                    }
                }
            }

            if showsChevron && !isSelected {
                Image(systemName: "chevron.right")
                    .font(LunaTheme.Font.microChevron)
                    .foregroundStyle(
                        effectiveFocused
                            ? (isDestructive ? LunaTheme.terracottaAlert : LunaTheme.linenPrimary)
                            : LunaTheme.sandMuted.opacity(0.65)
                    )
                    .fixedSize()
            }
        }
        .transaction { @Sendable in $0.animation = nil }
        .padding(.horizontal, LunaTokens.Layout.listRowPadX)
        .padding(.vertical, compactVertical ? 10 : LunaTokens.Layout.listRowPadY)
        .frame(minHeight: compactVertical ? 58 : LunaTokens.Layout.listRowMinH)
        .background {
            if effectiveFocused {
                if isDestructive {
                    shape.fill(LunaTheme.destructiveFocusedGradient)
                } else {
                    shape.fill(LunaTheme.modalRowFocusedGradient)
                }
            } else {
                shape.fill(rowBackgroundColor)
            }
        }
        .overlay {
            if effectiveFocused {
                shape
                    .strokeBorder(
                        isDestructive
                            ? LunaTheme.destructiveSpecularFocusRimGradient
                            : LunaTheme.specularFocusRimGradient,
                        lineWidth: LunaTheme.controlFocusedBorderWidth
                    )
                    .allowsHitTesting(false)
            }
        }
        .shadow(
            color: effectiveFocused ? Color.black.opacity(0.54) : .clear,
            radius: effectiveFocused ? 18 : 0,
            x: 0,
            y: effectiveFocused ? 8 : 0
        )
        .shadow(
            color: effectiveFocused ? glowTint.opacity(0.12) : .clear,
            radius: effectiveFocused ? 18 : 0,
            x: 0,
            y: effectiveFocused ? 6 : 0
        )
        .scaleEffect(reduceMotion ? 1.0 : (effectiveFocused ? LunaFocusStyle.listRowScale : 1.0))
        .animation(LunaFocusStyle.spring(reduceMotion: reduceMotion), value: effectiveFocused)
    }

    private var rowBackgroundColor: Color {
        LunaSelectableRow.resolveBackgroundColor(
            isFocused: effectiveFocused,
            isSelected: isSelected,
            isDestructive: isDestructive
        )
    }

    private var titleColor: Color {
        LunaListRow.resolveTitleColor(
            isDestructive: isDestructive,
            dimUnfocusedTitle: dimUnfocusedTitle,
            isFocused: effectiveFocused,
            isSelected: isSelected
        )
    }

    private var trailingColor: Color {
        LunaListRow.resolveTrailingColor(
            trailingTextProminent: trailingTextProminent,
            isDestructive: isDestructive,
            isFocused: effectiveFocused
        )
    }
}
