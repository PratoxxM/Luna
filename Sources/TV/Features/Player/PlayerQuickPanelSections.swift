import SwiftUI

extension PlayerQuickPanelView {
    // MARK: - Velg utgave

    @ViewBuilder
    var sourceList: some View {
        let activeCandidateId = viewModel.activeSession?.selectedCandidate.candidateId

        VStack(alignment: .leading, spacing: 4) {
            if viewModel.isLoadingAlternatives && viewModel.alternatives.isEmpty {
                LunaLoadingRow(message: "Henter tilgjengelige utgaver…")
                    .padding(.horizontal, 12)
                LunaSelectableRow(
                    title: "Lukk",
                    leadingSystemImage: "xmark",
                    compact: true,
                    hdrSafe: true,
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
                LunaSelectableRow(
                    title: "Prøv igjen",
                    leadingSystemImage: "arrow.clockwise",
                    compact: true,
                    hdrSafe: true,
                    externalIsFocused: focusedItemID == "src-empty"
                ) {
                    Task { await viewModel.loadAlternatives(forceRefresh: true) }
                }
                .id("src-empty")
                .focused($focusedItemID, equals: "src-empty")
                .prefersDefaultFocus(preferredActiveItemID == "src-empty", in: panelFocusNamespace)
                LunaSelectableRow(
                    title: "Lukk",
                    leadingSystemImage: "xmark",
                    compact: true,
                    hdrSafe: true,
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
                        compactForQuickPanel: true,
                        didJustFail: viewModel.failedCandidateIds.contains(cand.candidateId)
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

    nonisolated static func upscaleRowTitle(for mode: LowResUpscaleMode) -> String {
        switch mode {
        case .off: return "Av"
        case .auto: return "Automatisk"
        case .animeLineArt: return "Animasjon"
        }
    }

    nonisolated static let hdr10SwitchRowShowsChevron: Bool = true

    // MARK: - Bilde

    @ViewBuilder
    var pictureList: some View {
        let qos = viewModel.qosReporter
        VStack(alignment: .leading, spacing: 4) {
            LunaQuickPanelSectionHeader(title: "Bildeoppskalering")

            ForEach(LowResUpscaleMode.allCases) { mode in
                let rowID = "pic-upscale-\(mode.rawValue)"
                LunaSelectableRow(
                    title: Self.upscaleRowTitle(for: mode),
                    subtitle: mode.shortDescription,
                    isSelected: comfort.lowResUpscaleMode == mode,
                    compact: true,
                    hdrSafe: true,
                    externalIsFocused: focusedItemID == rowID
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

        LunaSelectableRowDivider()
            .padding(.vertical, 2)

        LunaQuickPanelSectionHeader(title: "Diagnostikk")

        HStack(alignment: .center, spacing: 20) {
            Text(LunaCopy.playerDiagnosticsHUDTitle)
                .font(LunaTheme.Font.cardTitle)
                .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                .lineLimit(1)

            Spacer(minLength: 16)

            LunaSegmentedControl(
                options: [
                    LunaSegmentedOption(false, title: "Av"),
                    LunaSegmentedOption(true, title: "På"),
                ],
                selection: comfort.showNerdHUD,
                compact: true,
                hdrSafe: true,
                externalFocus: $focusedItemID,
                focusID: { "pic-hud-\($0 ? "on" : "off")" }
            ) { enabled in
                comfort.showNerdHUD = enabled
            }
        }
        .padding(.horizontal, LunaTokens.Layout.listRowPadX)
        .padding(.vertical, 4)
        .focusSection()

        if qos.canSwitchToHDR10BaseLayer {
            VStack(alignment: .leading, spacing: 4) {
                LunaSelectableRow(
                    title: LunaCopy.switchToHDR10BaseLayerTitle,
                    subtitle: qos.suggestsHDR10BaseLayer
                        ? LunaCopy.hdr10FallbackRecommendedSubtitle
                        : LunaCopy.hdr10FallbackHintSubtitle,
                    trailingText: qos.suggestsHDR10BaseLayer ? "Anbefalt" : nil,
                    trailingTextProminent: qos.suggestsHDR10BaseLayer,
                    showsChevron: Self.hdr10SwitchRowShowsChevron,
                    compact: true,
                    hdrSafe: true,
                    externalIsFocused: focusedItemID == "pic-hdr10-baselayer"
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
    }
}
