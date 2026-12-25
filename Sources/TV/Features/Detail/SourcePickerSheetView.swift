import SwiftUI

struct SourcePickerSheetView: View {
    private enum FallbackFocus: Hashable {
        case retry
        case close
    }

    @Environment(AppSessionStore.self) private var sessionStore

    let context: SourcePickerContext
    let onSelectCandidate: (TvCandidateInfo, String?) -> Void
    let onCancel: () -> Void

    @State private var viewModel = SourcePickerViewModel()
    @State private var reloadAttempt: Int = 0
    @State private var focusNonce: Int = 0
    @State private var scrollViewportHeight: CGFloat = 0
    @State private var scrollContentHeight: CGFloat = 0
    @FocusState private var focusedCandidateID: String?
    @FocusState private var fallbackFocus: FallbackFocus?
    @Namespace private var sourcePickerFocusNamespace

    private static let scrollFadeHeight: CGFloat = 36
    /// Room for the focused row's rim and shadow, which the scroll view would otherwise clip.
    private static let focusOverhang: CGFloat = 14

    nonisolated static func roomTargetHeaderLabel(
        roomName: String,
        hardwareProfile: String
    ) -> String {
        let cleanRoom = roomName.trimmingCharacters(in: .whitespacesAndNewlines)
        let profileLower = hardwareProfile.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let roomLower = cleanRoom.lowercased()
        let spec: String
        if profileLower == "dv-fel-714" || roomLower.contains("kjeller") || roomLower.contains("kino") {
            spec = "DV FEL / Atmos"
        } else if profileLower == "hdr10-512" || roomLower.contains("stua") {
            spec = "4K HDR / Atmos"
        } else {
            spec = "4K HDR"
        }
        return cleanRoom.isEmpty ? spec : "\(cleanRoom)\u{00A0}· \(spec)"
    }

    private var isScrollable: Bool {
        scrollViewportHeight > 10 && scrollContentHeight > scrollViewportHeight + 2
    }

    nonisolated static func preferredDefaultCandidateID(
        candidates: [TvCandidateInfo],
        activeCandidateId: String?
    ) -> String? {
        if let active = activeCandidateId,
           candidates.contains(where: { $0.candidateId == active }) {
            return active
        }
        if let marked = candidates.first(where: { $0.isActive == true }) {
            return marked.id
        }
        return candidates.first?.id
    }

    nonisolated static func shouldTriggerDefaultFocus(
        wasLoading: Bool,
        isLoading: Bool,
        errorMessage: String?,
        candidates: [TvCandidateInfo]
    ) -> Bool {
        wasLoading && !isLoading && errorMessage == nil && !candidates.isEmpty
    }

    private var preferredDefaultCandidateID: String? {
        Self.preferredDefaultCandidateID(
            candidates: viewModel.candidates,
            activeCandidateId: viewModel.activeCandidateId
        )
    }

    var body: some View {
        let defaultID = preferredDefaultCandidateID
        let hasInteractiveCandidates = !viewModel.isLoading && viewModel.errorMessage == nil && !viewModel.candidates.isEmpty

        LunaSheetContainer(
            title: "Velg utgave",
            titleUsesSerif: true,
            subtitle: context.displaySubject,
            trailingMeta: Self.roomTargetHeaderLabel(
                roomName: sessionStore.roomName,
                hardwareProfile: sessionStore.hardwareProfile
            ),
            width: .wide,
            maxHeight: 860,
            onClose: onCancel
        ) {
            if viewModel.isLoading {
                LunaLoadingRow(message: "Henter tilgjengelige utgaver…")
            } else if let errorMessage = viewModel.errorMessage {
                VStack(alignment: .leading, spacing: 16) {
                    LunaInlineError(
                        message: errorMessage,
                        focused: $fallbackFocus,
                        equals: .retry,
                        defaultFocusNamespace: sourcePickerFocusNamespace
                    ) {
                        reloadAttempt &+= 1
                    }

                    LunaPillButton("Lukk", prominence: .subtleChip) {
                        onCancel()
                    }
                    .focused($fallbackFocus, equals: .close)
                }
                .defaultFocus($fallbackFocus, .retry, priority: .userInitiated)
                .focusScope(sourcePickerFocusNamespace)
            } else if viewModel.candidates.isEmpty {
                LunaEmptyState(
                    headline: "Fant ingen tilgjengelige utgaver for denne tittelen.",
                    actionTitle: "Lukk",
                    actionSymbol: "xmark",
                    focused: $fallbackFocus,
                    equals: .close,
                    defaultFocusNamespace: sourcePickerFocusNamespace,
                    onAction: onCancel
                )
                .defaultFocus($fallbackFocus, .close, priority: .userInitiated)
                .focusScope(sourcePickerFocusNamespace)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LunaListGroup(showsSurface: false) {
                        ForEach(Array(viewModel.candidates.enumerated()), id: \.element.id) { index, candidate in
                            let isCurrent = viewModel.activeCandidateId != nil
                                ? (candidate.candidateId == viewModel.activeCandidateId)
                                : (candidate.isActive == true)
                            SourceCandidateRowView(
                                candidate: candidate,
                                isRecommended: index == 0,
                                isSelected: isCurrent,
                                activeStatusLabel: "Valgt",
                                isFocused: focusedCandidateID == candidate.id
                            ) {
                                viewModel.selectCandidate(
                                    candidate,
                                    isCurrent: isCurrent,
                                    onSelectCandidate: onSelectCandidate
                                )
                            }
                            .focused($focusedCandidateID, equals: candidate.id)
                            .prefersDefaultFocus(candidate.id == defaultID, in: sourcePickerFocusNamespace)

                            if index < viewModel.candidates.count - 1 {
                                LunaSelectableRowDivider()
                            }
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, isScrollable ? 56 : 16)
                    .padding(.horizontal, Self.focusOverhang)
                    .onGeometryChange(for: CGFloat.self) { geo in
                        geo.size.height
                    } action: { newHeight in
                        if newHeight > 10, abs(scrollContentHeight - newHeight) > 1 {
                            scrollContentHeight = newHeight
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { geo in
                    geo.size.height
                } action: { newHeight in
                    if newHeight > 10, abs(scrollViewportHeight - newHeight) > 1 {
                        scrollViewportHeight = newHeight
                    }
                }
                .lunaVerticalScrollFadeMask(
                    enabled: isScrollable,
                    topHeight: Self.scrollFadeHeight,
                    bottomHeight: Self.scrollFadeHeight
                )
                .padding(.horizontal, -Self.focusOverhang)
                .defaultFocus($focusedCandidateID, defaultID, priority: .userInitiated)
                .focusScope(sourcePickerFocusNamespace)
                .lunaEntryFocusTarget(
                    nonce: focusNonce,
                    isActive: hasInteractiveCandidates,
                    triggerOnInitialNonZeroNonce: true,
                    focus: $focusedCandidateID,
                    target: { preferredDefaultCandidateID }
                )
            }
        }
        .onAppear {
            viewModel.handleAppear()
            if hasInteractiveCandidates {
                focusNonce &+= 1
            }
        }
        .onChange(of: viewModel.isLoading) { wasLoading, isLoading in
            if isLoading {
                focusedCandidateID = nil
                fallbackFocus = nil
            } else if viewModel.errorMessage != nil {
                fallbackFocus = .retry
            } else if viewModel.candidates.isEmpty {
                fallbackFocus = .close
            } else if Self.shouldTriggerDefaultFocus(
                wasLoading: wasLoading,
                isLoading: isLoading,
                errorMessage: viewModel.errorMessage,
                candidates: viewModel.candidates
            ) {
                focusNonce &+= 1
            }
        }
        .onChange(of: defaultID) { _, newDefaultID in
            if hasInteractiveCandidates, focusedCandidateID == nil, newDefaultID != nil {
                focusNonce &+= 1
            }
        }
        .task(id: reloadAttempt) {
            await loadCandidates()
        }
        .onDisappear {
            viewModel.handleDisappear()
        }
    }

    private func loadCandidates() async {
        await viewModel.loadCandidates(
            context: context,
            client: sessionStore.makeClient(),
            onUnauthorized: {
                sessionStore.unpairDevice()
                onCancel()
            }
        )
    }
}
