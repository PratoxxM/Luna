import SwiftUI

/// Shared structured release/source row shared between pre-play `SourcePickerSheetView`
/// and in-player `Velg utgave` popover (`PlayerQuickPanelView`).
struct SourceCandidateRowView: View {
    let candidate: TvCandidateInfo
    let isRecommended: Bool
    let isSelected: Bool
    let activeStatusLabel: String
    let isFocused: Bool
    var dimUnfocusedTitle: Bool = false
    var compactForQuickPanel: Bool = false
    let action: () -> Void

    init(
        candidate: TvCandidateInfo,
        isRecommended: Bool,
        isSelected: Bool,
        activeStatusLabel: String,
        isFocused: Bool,
        dimUnfocusedTitle: Bool = false,
        compactForQuickPanel: Bool = false,
        action: @escaping () -> Void
    ) {
        self.candidate = candidate
        self.isRecommended = isRecommended
        self.isSelected = isSelected
        self.activeStatusLabel = activeStatusLabel
        self.isFocused = isFocused
        self.dimUnfocusedTitle = dimUnfocusedTitle
        self.compactForQuickPanel = compactForQuickPanel
        self.action = action
    }

    private func tagTextColor(for tone: TvCandidateTagTone) -> Color {
        switch tone {
        case .nvme: return LunaTheme.tierNvme.opacity(0.90)
        case .archive: return LunaTheme.sandMuted
        case .stream: return LunaTheme.primaryRestingIconColor
        case .language: return LunaTheme.linenPrimary.opacity(compactForQuickPanel ? 0.82 : 0.86)
        case .neutral: return LunaTheme.sandMuted
        }
    }

    var body: some View {
        let title = compactForQuickPanel
            ? candidate.formattedSourceHeadline
            : candidate.quickRowTitle(isRecommended: isRecommended)
        let technicalLine = candidate.technicalSubtitle(compactForQuickPanel: compactForQuickPanel)
        let trailingTags = candidate.structuredTrailingTags(compactForQuickPanel: compactForQuickPanel)

        Button(action: action) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(LunaTheme.Font.cardTitle)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if !technicalLine.isEmpty {
                        Text(technicalLine)
                            .font(LunaTheme.Font.subtitle.monospacedDigit())
                            .foregroundStyle(LunaTheme.sandMuted.opacity(0.72))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 10) {
                    ForEach(trailingTags, id: \.label) { tag in
                        let chipShape = RoundedRectangle(cornerRadius: 6, style: .continuous)
                        Text(tag.label)
                            .font(LunaTheme.Font.badge.weight(.medium))
                            .foregroundStyle(tagTextColor(for: tag.tone))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background {
                                ZStack {
                                    chipShape.fill(LunaTheme.gridCellRestingFill.opacity(0.92))
                                    chipShape.fill(LunaTheme.surfacePanel.opacity(0.86))
                                }
                            }
                            .overlay {
                                chipShape
                                    .strokeBorder(
                                        LunaTheme.topLightEdgeGradient(
                                            topColor: LunaTheme.warmSpecular.opacity(0.14),
                                            sideColor: LunaTheme.warmSpecular.opacity(0.03)
                                        ),
                                        lineWidth: 0.75
                                    )
                                    .allowsHitTesting(false)
                            }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)

                Image(systemName: "checkmark")
                    .font(LunaTheme.Font.listRowIcon)
                    .foregroundStyle(isSelected ? LunaTheme.primaryRestingIconColor : .clear)
                    .frame(width: 28, alignment: .center)
                    .accessibilityHidden(!isSelected)
            }
            .padding(.horizontal, LunaTokens.Layout.listRowPadX)
            .padding(.vertical, compactForQuickPanel ? 10 : LunaTokens.Layout.listRowPadY)
            .frame(minHeight: compactForQuickPanel ? 58 : LunaTokens.Layout.listRowMinH)
        }
        .buttonStyle(
            LunaSelectableRowButtonStyle(
                isSelected: isSelected,
                isDestructive: false,
                hdrSafe: compactForQuickPanel,
                externalIsFocused: isFocused,
                cornerRadius: LunaTheme.modalRowRadius,
                usesRestingCardSurface: false
            )
        )
        .focusEffectDisabled(true)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}
