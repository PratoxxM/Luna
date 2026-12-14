import SwiftUI
import AetherBridge

extension PlayerQuickPanelView {
    // MARK: - Velg utgave

    @ViewBuilder
    var sourceList: some View {
        let activeCandidateId = viewModel.activeSession?.selectedCandidate.candidateId

        VStack(alignment: .leading, spacing: 4) {
            if viewModel.isLoadingAlternatives && viewModel.alternatives.isEmpty {
                LunaLoadingRow(message: "Henter tilgjengelige utgaver…")
                    .padding(.horizontal, 12)
                LunaListRow(
                    title: "Lukk",
                    leadingSystemImage: "xmark",
                    dimUnfocusedTitle: true,
                    externalIsFocused: focusedItemID == "src-empty"
                ) {
                    onClose(false)
                }
                .id("src-empty")
                .focused($focusedItemID, equals: "src-empty")
                .prefersDefaultFocus(preferredActiveItemID == "src-empty", in: panelFocusNamespace)
            } else if viewModel.alternatives.isEmpty {
                Text("Ingen alternative utgaver funnet for denne tittelen.")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.muted)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                LunaListRow(
                    title: "Prøv igjen",
                    leadingSystemImage: "arrow.clockwise",
                    dimUnfocusedTitle: true,
                    externalIsFocused: focusedItemID == "src-empty"
                ) {
                    Task { await viewModel.loadAlternatives(forceRefresh: true) }
                }
                .id("src-empty")
                .focused($focusedItemID, equals: "src-empty")
                .prefersDefaultFocus(preferredActiveItemID == "src-empty", in: panelFocusNamespace)
                LunaListRow(
                    title: "Lukk",
                    leadingSystemImage: "xmark",
                    dimUnfocusedTitle: true,
                    externalIsFocused: focusedItemID == "src-empty-close"
                ) {
                    onClose(false)
                }
                .id("src-empty-close")
                .focused($focusedItemID, equals: "src-empty-close")
            } else {
                ForEach(Array(viewModel.alternatives.enumerated()), id: \.element.id) { idx, cand in
                    let isCurrent = activeCandidateId != nil
                        ? (cand.candidateId == activeCandidateId)
                        : (cand.isActive == true)
                    let rowID = "src-\(cand.candidateId)"
                    SourceCandidateRowView(
                        candidate: cand,
                        isRecommended: idx == 0,
                        isSelected: isCurrent,
                        activeStatusLabel: "Spilles nå",
                        isFocused: focusedItemID == rowID,
                        dimUnfocusedTitle: true,
                        compactForQuickPanel: true
                    ) {
                        if !isCurrent {
                            viewModel.triggerSourceSwitch(to: cand.candidateId)
                        }
                        onClose(false)
                    }
                    .id(rowID)
                    .focused($focusedItemID, equals: rowID)
                    .prefersDefaultFocus(preferredActiveItemID == rowID, in: panelFocusNamespace)
                }
            }
        }
        .quickPanelRowTabSwitch(
            enabled: canSwitchTabs,
            focusedItemID: focusedItemID,
            onSwitchTab: onSwitchTab
        )
    }

    // MARK: - Bilde

    @ViewBuilder
    var pictureList: some View {
        let qos = viewModel.qosReporter
        VStack(alignment: .leading, spacing: 4) {
            LunaQuickPanelSectionHeader(title: "Bildeoppskalering")

            ForEach(LowResUpscaleMode.allCases) { mode in
                let rowID = "pic-upscale-\(mode.rawValue)"
                LunaListRow(
                    title: "Oppskalering: \(mode.displayTitle)",
                    subtitle: mode.shortDescription,
                    isSelected: comfort.lowResUpscaleMode == mode,
                    dimUnfocusedTitle: true,
                    externalIsFocused: focusedItemID == rowID,
                    compactVertical: true
                ) {
                    viewModel.trackController.setUpscaleModeLive(mode)
                }
                .id(rowID)
                .focused($focusedItemID, equals: rowID)
                .prefersDefaultFocus(preferredActiveItemID == rowID, in: panelFocusNamespace)
            }
        }
        .quickPanelRowTabSwitch(
            enabled: canSwitchTabs,
            focusedItemID: focusedItemID,
            onSwitchTab: onSwitchTab
        )

        LunaListDivider()
            .padding(.vertical, 2)

        LunaQuickPanelSectionHeader(title: "Diagnostikk")

        HStack(alignment: .center, spacing: 20) {
            VStack(alignment: .leading, spacing: 3) {
                Text(LunaCopy.playerDiagnosticsHUDTitle)
                    .font(LunaTheme.Font.cardTitle)
                    .foregroundStyle(LunaTheme.linen)
                    .lineLimit(1)

                Text("Viser teknisk strøm- og dekodingsinfo på skjermen")
                    .font(LunaTheme.Font.subtitle)
                    .foregroundStyle(LunaTheme.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 16)

            LunaSegmentedControl(
                options: [
                    LunaSegmentedOption(false, title: "Av"),
                    LunaSegmentedOption(true, title: "På"),
                ],
                selection: comfort.showNerdHUD,
                compact: true
            ) { enabled in
                comfort.showNerdHUD = enabled
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .focusSection()

        if qos.canSwitchToHDR10BaseLayer {
            VStack(alignment: .leading, spacing: 4) {
                LunaListRow(
                    title: LunaCopy.switchToHDR10BaseLayerTitle,
                    subtitle: qos.suggestsHDR10BaseLayer
                        ? LunaCopy.hdr10FallbackRecommendedSubtitle
                        : LunaCopy.hdr10FallbackHintSubtitle,
                    trailingText: qos.suggestsHDR10BaseLayer ? "Anbefalt" : nil,
                    trailingTextProminent: qos.suggestsHDR10BaseLayer,
                    dimUnfocusedTitle: true,
                    externalIsFocused: focusedItemID == "pic-hdr10-baselayer",
                    compactVertical: true
                ) {
                    viewModel.switchToHDR10BaseLayer()
                }
                .id("pic-hdr10-baselayer")
                .focused($focusedItemID, equals: "pic-hdr10-baselayer")
            }
            .quickPanelRowTabSwitch(
                enabled: canSwitchTabs,
                focusedItemID: focusedItemID,
                onSwitchTab: onSwitchTab
            )
        }

        Text(qos.videoFormatSummaryLine)
            .font(LunaTheme.Font.badge.monospacedDigit())
            .foregroundStyle(LunaTheme.moonlight)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: LunaTokens.Radius.chip, style: .continuous)
                    .fill(LunaTheme.canvas.opacity(0.78))
            )
            .overlay(
                RoundedRectangle(cornerRadius: LunaTokens.Radius.chip, style: .continuous)
                    .strokeBorder(LunaTheme.warmBorder, lineWidth: 1.0)
            )
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .padding(.bottom, 2)
    }
}
