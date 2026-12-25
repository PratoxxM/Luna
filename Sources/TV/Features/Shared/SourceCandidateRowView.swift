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
    var didJustFail: Bool = false
    let action: () -> Void

    init(
        candidate: TvCandidateInfo,
        isRecommended: Bool,
        isSelected: Bool,
        activeStatusLabel: String,
        isFocused: Bool,
        dimUnfocusedTitle: Bool = false,
        compactForQuickPanel: Bool = false,
        didJustFail: Bool = false,
        action: @escaping () -> Void
    ) {
        self.candidate = candidate
        self.isRecommended = isRecommended
        self.isSelected = isSelected
        self.activeStatusLabel = activeStatusLabel
        self.isFocused = isFocused
        self.dimUnfocusedTitle = dimUnfocusedTitle
        self.compactForQuickPanel = compactForQuickPanel
        self.didJustFail = didJustFail
        self.action = action
    }

    nonisolated static let nvmeTagTextColor: Color = LunaTheme.pairingDigitChampagne
    nonisolated static let nvmeTagFillColor: Color = Color(red: 40.0 / 255.0, green: 31.0 / 255.0, blue: 22.0 / 255.0)
    nonisolated static let secondaryTierTagFillColor: Color = Color(red: 29.0 / 255.0, green: 23.0 / 255.0, blue: 17.0 / 255.0)
    nonisolated static let checkmarkColumnWidth: CGFloat = 30
    nonisolated static let languageTagMinWidth: CGFloat = 82
    nonisolated static let storageTagMinWidth: CGFloat = 122

    nonisolated static func minWidth(for tone: TvCandidateTagTone) -> CGFloat {
        tone == .language ? languageTagMinWidth : storageTagMinWidth
    }

    nonisolated static func tagTextColor(for tone: TvCandidateTagTone, hdrSafe: Bool) -> Color {
        switch tone {
        case .nvme: return hdrSafe ? nvmeTagTextColor.opacity(0.92) : nvmeTagTextColor
        case .archive, .stream, .neutral: return hdrSafe ? LunaTheme.sandMuted.opacity(0.90) : LunaTheme.sandMuted
        case .language: return hdrSafe ? LunaTheme.hdrSafeTextPrimary : LunaTheme.linenPrimary.opacity(0.86)
        }
    }

    nonisolated static func tagFillColor(for tone: TvCandidateTagTone) -> Color {
        tone == .nvme ? nvmeTagFillColor : secondaryTierTagFillColor
    }

    /// The mark leads the line, so truncation takes the technical details first.
    private func technicalText(_ line: String) -> Text {
        guard didJustFail else { return Text(line) }
        let mark = Text(LunaCopy.sourceJustFailed)
            .foregroundStyle(LunaTheme.terracottaAlert)
        return line.isEmpty ? mark : Text("\(mark)\u{00A0}· \(line)")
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

                    if didJustFail || !technicalLine.isEmpty {
                        technicalText(technicalLine)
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
                            .foregroundStyle(Self.tagTextColor(for: tag.tone, hdrSafe: compactForQuickPanel))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .frame(minWidth: Self.minWidth(for: tag.tone), alignment: .center)
                            .background {
                                chipShape.fill(Self.tagFillColor(for: tag.tone))
                            }
                            .overlay {
                                chipShape
                                    .strokeBorder(
                                        LunaTheme.topLightEdgeGradient(
                                            topColor: tag.tone == .nvme
                                                ? LunaTheme.pairingDigitChampagne.opacity(0.30)
                                                : LunaTheme.warmSpecular.opacity(0.11),
                                            sideColor: tag.tone == .nvme
                                                ? LunaTheme.warmSpecular.opacity(0.03)
                                                : LunaTheme.warmSpecular.opacity(0.02)
                                        ),
                                        lineWidth: tag.tone == .nvme ? 0.8 : 0.75
                                    )
                                    .allowsHitTesting(false)
                            }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)

                Image(systemName: "checkmark")
                    .font(LunaTheme.Font.listRowIcon)
                    .foregroundStyle(isSelected ? LunaTheme.primaryRestingIconColor : .clear)
                    .frame(width: Self.checkmarkColumnWidth, alignment: .center)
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
