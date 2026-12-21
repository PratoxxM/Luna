import SwiftUI

struct MobileHomeView: View {
    let session: AppSessionStore
    @Bindable var viewModel: HomeViewModel
    let routeClassification: AudioRouteClassification

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                headerRow

                if viewModel.isInitialColdFetch && viewModel.visibleRows.isEmpty {
                    MobileLoadingView(message: "Henter kveldens filmer og serier…")
                        .frame(minHeight: 320)
                } else if let error = viewModel.errorMessage, viewModel.visibleRows.isEmpty {
                    MobileStateView(
                        title: "Kunne ikke laste Hjem",
                        message: error,
                        systemImage: "wifi.exclamationmark",
                        retryTitle: "Prøv igjen"
                    ) {
                        Task { await viewModel.revalidateHome(forceUnconditional: true, session: session) }
                    }
                    .frame(minHeight: 320)
                } else {
                    if let spotlight = spotlightCard {
                        spotlightBanner(spotlight)
                    }
                    ForEach(viewModel.visibleRows) { row in
                        MobileShelfSection(row: row, client: session.makeClient())
                    }
                }
            }
            .padding(.bottom, 28)
        }
        .background(MobileAmbientBackground())
        .refreshable {
            await viewModel.revalidateHome(forceUnconditional: true, session: session)
        }
        .task {
            await viewModel.handleActivation(session: session, isActiveTab: true)
        }
        .onChange(of: session.homeRefreshNonce) { _, next in
            viewModel.handleHomeRefreshNonceChange(next, isActiveTab: true, session: session)
        }
    }

    private var headerRow: some View {
        HStack {
            HStack(spacing: 8) {
                LunaCrescentShape()
                    .fill(LunaTheme.champagneLight)
                    .frame(width: 22, height: 22)
                Text("Luna")
                    .font(LunaTheme.Font.titleSerif)
                    .foregroundStyle(LunaTheme.linenPrimary)
            }
            Spacer()
            MobileAudioRouteBadge(classification: routeClassification)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var spotlightCard: TvMediaCard? {
        viewModel.homePayload?.tonight?.item ?? viewModel.visibleRows.first?.items.first
    }

    private func spotlightBanner(_ card: TvMediaCard) -> some View {
        NavigationLink(value: MobileRouteItem(card: card)) {
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .frame(height: 220)
                    .overlay {
                        CachedArtworkView(
                            url: session.makeClient()?.resolveArtworkURL(card.preferredLandscapePath ?? card.posterUrl, target: .landscape2x),
                            client: session.makeClient(),
                            maxPixelSize: 1080,
                            blurHash: card.blurHash,
                            dominantColor: card.dominantColor,
                            placeholderSymbol: "film"
                        )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(
                        LinearGradient(
                            colors: [.clear, LunaTokens.Surface.canvas.opacity(0.92)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(LunaTheme.warmSpecular.opacity(0.12), lineWidth: 0.8)
                    )

                VStack(alignment: .leading, spacing: 6) {
                    if let reason = viewModel.tonightReasonLabel {
                        MobileChipBadge(text: reason, highlighted: true)
                    }
                    Text(card.title)
                        .font(LunaTheme.Font.titleSerif)
                        .foregroundStyle(LunaTheme.linenPrimary)
                        .lineLimit(2)
                    HStack(spacing: 8) {
                        if let year = card.year {
                            Text(String(year))
                                .font(LunaTheme.Font.caption)
                                .foregroundStyle(LunaTheme.sandMuted)
                        }
                        if card.availability?.isPhysicalLocal == true {
                            MobileChipBadge(text: "Klar nå", highlighted: false)
                        }
                    }
                }
                .padding(16)
            }
            .padding(.horizontal, 16)
        }
        .buttonStyle(.plain)
    }
}
