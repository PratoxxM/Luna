import SwiftUI

struct LunaCounterCapsule: View {
    let text: String

    var body: some View {
        Text(text)
            .font(LunaTheme.Font.badge.monospacedDigit())
            .foregroundStyle(LunaTheme.moonlight)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .background(Capsule().fill(LunaTheme.surfaceRaised))
            .overlay(
                Capsule()
                    .strokeBorder(LunaTheme.warmBorder, lineWidth: LunaTokens.Layout.hairlineWidth)
            )
    }
}

/// Canonical sentence-case section header with optional muted trailing metadata or action.
struct LunaSectionHeader<Trailing: View>: View {
    let title: String
    let metaText: String?
    @ViewBuilder let trailing: () -> Trailing

    init(
        title: String,
        metaText: String? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.title = title
        self.metaText = metaText
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title)
                .font(LunaTheme.Font.sectionTitle)
                .foregroundStyle(LunaTheme.linen)
                .lineLimit(1)

            Spacer(minLength: 16)

            if let metaText, !metaText.isEmpty {
                LunaCounterCapsule(text: metaText)
            }

            trailing()
        }
    }
}

extension LunaSectionHeader where Trailing == EmptyView {
    init(title: String, metaText: String? = nil) {
        self.init(title: title, metaText: metaText) {
            EmptyView()
        }
    }
}

/// Single-frame container (`r18` `Surface.lv1` + `0.5 pt` top light edge) for grouped rows,
/// or a frameless vertical stack (`showsSurface: false`) when placed directly inside a sheet/popover.
struct LunaListGroup<Content: View>: View {
    let showsSurface: Bool
    @ViewBuilder let content: () -> Content

    init(showsSurface: Bool = true, @ViewBuilder content: @escaping () -> Content) {
        self.showsSurface = showsSurface
        self.content = content
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: LunaTokens.Radius.card, style: .continuous)
        let stack = VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        if showsSurface {
            stack
                .background(shape.fill(LunaTheme.surface))
                .clipShape(shape)
                .overlay(
                    shape
                        .strokeBorder(LunaTheme.warmBorder, lineWidth: 1.0)
                        .allowsHitTesting(false)
                )
        } else {
            stack
        }
    }
}

/// Inset `0.5 pt` divider matching `@2x` 1-pixel physical hairlines between rows inside `LunaListGroup`.
struct LunaListDivider: View {
    init() {}

    var body: some View {
        Rectangle()
            .fill(LunaTokens.Edge.divider)
            .frame(height: LunaTokens.Layout.hairlineWidth)
            .padding(.horizontal, LunaTokens.Layout.listRowPadX)
    }
}

/// Read-only key/value row inside a `LunaListGroup` or `LunaSheetContainer`.
struct LunaInfoRow: View {
    let title: String
    let value: String

    init(title: String, value: String) {
        self.title = title
        self.value = value
    }

    var body: some View {
        HStack(spacing: 16) {
            Text(title)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.muted)
            Spacer(minLength: 16)
            Text(value)
                .font(LunaTheme.Font.subtitle.monospacedDigit())
                .foregroundStyle(LunaTheme.moonlight)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, LunaTokens.Layout.listRowPadX)
        .padding(.vertical, 14)
        .frame(minHeight: 60)
    }
}

/// Non-interactive container row pairing a title (and optional 1-line data subtitle or custom subtitle badges) with inline controls.
struct LunaControlRow<Controls: View, SubtitleContent: View>: View {
    let title: String
    let subtitle: String?
    let axis: Axis
    @ViewBuilder let controls: () -> Controls
    @ViewBuilder let subtitleContent: () -> SubtitleContent

    init(
        title: String,
        subtitle: String? = nil,
        axis: Axis = .horizontal,
        @ViewBuilder controls: @escaping () -> Controls,
        @ViewBuilder subtitleContent: @escaping () -> SubtitleContent
    ) {
        self.title = title
        self.subtitle = subtitle
        self.axis = axis
        self.controls = controls
        self.subtitleContent = subtitleContent
    }

    private var labelBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(LunaTheme.Font.cardTitle)
                .foregroundStyle(LunaTheme.linen)
                .fixedSize(horizontal: false, vertical: true)

            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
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
        @ViewBuilder controls: @escaping () -> Controls
    ) {
        self.init(title: title, subtitle: subtitle, axis: axis, controls: controls) {
            EmptyView()
        }
    }
}

struct LunaToggleStatusPill: View {
    let isOn: Bool
    let isFocused: Bool

    var body: some View {
        LunaToggleSwitch(isOn: isOn, isFocused: isFocused)
    }
}

struct LunaQuickPanelSectionHeader: View {
    let title: String

    var body: some View {
        Text(title.uppercased(with: Locale(identifier: "nb_NO")))
            .font(LunaTheme.Font.badge.weight(.semibold))
            .tracking(1.2)
            .foregroundStyle(LunaTheme.muted)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }
}

/// Canonical interactive row (`minH 72`, `1.0x` scale, `surfaceSelected` + `3 pt` leading amber bar on focus).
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
        if isDestructive { return LunaTheme.coral }
        return isFocused ? LunaTheme.linen : LunaTheme.moonlight
    }

    nonisolated static func resolveTitleColor(
        isDestructive: Bool,
        dimUnfocusedTitle: Bool,
        isFocused: Bool,
        isSelected: Bool
    ) -> Color {
        if isDestructive { return LunaTheme.coral }
        if dimUnfocusedTitle && !isFocused && !isSelected {
            return LunaTheme.moonlight
        }
        return LunaTheme.linen
    }

    nonisolated static func resolveTrailingColor(
        trailingTextProminent: Bool,
        isDestructive: Bool,
        isFocused: Bool
    ) -> Color {
        if trailingTextProminent {
            return isDestructive ? LunaTheme.coral : LunaTheme.linen
        }
        return isFocused ? LunaTheme.moonlight : LunaTheme.muted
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
        .lunaChromelessButton(RoundedRectangle(cornerRadius: LunaTokens.Radius.card, style: .continuous))
        .focused($isDirectFocused)
    }
}

private struct LunaListRowLabel: View {
    @Environment(\.isFocused) private var envFocused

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
                        .foregroundStyle(effectiveFocused ? LunaTheme.moonlight : LunaTheme.muted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let trailingToggleState {
                LunaToggleStatusPill(isOn: trailingToggleState, isFocused: effectiveFocused)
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
                                .foregroundStyle(LunaTheme.amber)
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
                            ? (isDestructive ? LunaTheme.coral : LunaTheme.linen)
                            : LunaTheme.muted
                    )
                    .fixedSize()
            }
        }
        .transaction { $0.animation = nil }
        .padding(.horizontal, LunaTokens.Layout.listRowPadX)
        .padding(.vertical, compactVertical ? 10 : LunaTokens.Layout.listRowPadY)
        .frame(minHeight: compactVertical ? 58 : LunaTokens.Layout.listRowMinH)
        .background(
            RoundedRectangle(cornerRadius: LunaTokens.Radius.card, style: .continuous)
                .fill(rowBackgroundColor)
                .transaction { $0.animation = nil }
        )
        .overlay(alignment: .leading) {
            if isSelected {
                Capsule()
                    .fill(isDestructive ? LunaTheme.coral : LunaTheme.amber)
                    .frame(width: 3)
                    .padding(.vertical, 10)
                    .padding(.leading, 6)
                    .allowsHitTesting(false)
                    .transaction { $0.animation = nil }
            }
        }
        .overlay {
            if effectiveFocused {
                RoundedRectangle(cornerRadius: LunaTokens.Radius.card, style: .continuous)
                    .strokeBorder(
                        isDestructive ? LunaTheme.coral : LunaTheme.amber,
                        lineWidth: LunaFocusStyle.borderWidth
                    )
                    .allowsHitTesting(false)
                    .transaction { $0.animation = nil }
            }
        }
    }

    private var rowBackgroundColor: Color {
        if effectiveFocused {
            return isDestructive ? LunaTokens.Status.dangerBg : LunaTheme.surfaceSelected
        }
        return isSelected ? LunaTheme.surfaceElevated : Color.clear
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
