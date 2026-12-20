import SwiftUI

struct MobileSourcePickerSheet: View {
    let context: SourcePickerContext
    let client: LunaCoreClient?
    let onUnauthorized: () -> Void
    let onPick: (TvCandidateInfo, String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var viewModel = SourcePickerViewModel()

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isLoading && viewModel.candidates.isEmpty {
                    MobileLoadingView(message: "Henter tilgjengelige kilder…")
                } else if let err = viewModel.errorMessage, viewModel.candidates.isEmpty {
                    MobileStateView(
                        title: "Ingen kilder funnet",
                        message: err,
                        systemImage: "opticaldisc",
                        retryTitle: "Prøv igjen"
                    ) {
                        Task {
                            await viewModel.loadCandidates(
                                context: context,
                                client: client,
                                onUnauthorized: onUnauthorized
                            )
                        }
                    }
                } else {
                    List(viewModel.candidates, id: \.candidateId) { cand in
                        Button {
                            onPick(cand, viewModel.resolvedPrepareToken)
                        } label: {
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(cand.displayHeadline)
                                        .font(LunaTheme.Font.cardTitle)
                                        .foregroundStyle(LunaTheme.linenPrimary)
                                        .lineLimit(2)
                                    Text(metadataLine(for: cand))
                                        .font(LunaTheme.Font.caption)
                                        .foregroundStyle(LunaTheme.sandMuted)
                                        .lineLimit(1)
                                }
                                Spacer()
                                if cand.candidateId == viewModel.activeCandidateId {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(LunaTheme.Font.listRowIcon)
                                        .foregroundStyle(LunaTheme.champagneLight)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(LunaTheme.surfaceCard)
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(MobileAmbientBackground())
            .navigationTitle("Velg kilde")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Lukk") { dismiss() }
                        .foregroundStyle(LunaTheme.champagneLight)
                }
            }
        }
        .task {
            viewModel.handleAppear()
            await viewModel.loadCandidates(
                context: context,
                client: client,
                onUnauthorized: onUnauthorized
            )
        }
    }

    private func metadataLine(for cand: TvCandidateInfo) -> String {
        var parts: [String] = []
        if let res = cand.resolution, !res.isEmpty { parts.append(res) }
        if let range = cand.videoRangeType, !range.isEmpty { parts.append(range) }
        if let audio = cand.audioCodec, !audio.isEmpty { parts.append(audio) }
        if let bytes = cand.sizeBytes, bytes > 0,
           let formatted = LunaByteFormatter.formatBinarySize(bytes: bytes, gbDecimals: 1) {
            parts.append(formatted)
        }
        return parts.joined(separator: " · ")
    }
}
