import SwiftUI

struct MobileSearchView: View {
    let session: AppSessionStore
    @Bindable var viewModel: SearchViewModel

    @Environment(\.horizontalSizeClass) private var sizeClass

    private var columns: [GridItem] { MobilePosterGrid.columns(for: sizeClass) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(TvSearchKindFilter.allCases) { kind in
                            MobileFilterPill(
                                title: viewModel.filterSegmentTitle(for: kind),
                                isSelected: viewModel.selectedKind == kind
                            ) {
                                viewModel.selectedKind = kind
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                if viewModel.trimmedQuery.isEmpty {
                    if !viewModel.recentSearches.isEmpty {
                        recentSearchesSection
                    }
                    if !viewModel.popularItems.isEmpty {
                        popularSection
                    }
                } else if viewModel.isSearching && viewModel.results.isEmpty {
                    MobileLoadingView(message: "Søker i LunaCore…")
                        .frame(minHeight: 240)
                } else if let err = viewModel.errorMessage, viewModel.results.isEmpty {
                    MobileStateView(
                        title: "Søk feilet",
                        message: err,
                        systemImage: "magnifyingglass",
                        retryTitle: "Prøv igjen"
                    ) {
                        viewModel.triggerRetry()
                    }
                    .frame(minHeight: 240)
                } else if viewModel.results.isEmpty && viewModel.hasCompletedSearchForCurrentQuery {
                    MobileStateView(
                        title: "Ingen treff",
                        message: "Fant ingen filmer eller serier for «\(viewModel.trimmedQuery)».",
                        systemImage: "magnifyingglass"
                    )
                    .frame(minHeight: 240)
                } else {
                    if !viewModel.resultsSummaryText.isEmpty {
                        Text(viewModel.resultsSummaryText)
                            .font(LunaTheme.Font.caption)
                            .foregroundStyle(LunaTheme.sandMuted)
                            .padding(.horizontal, 16)
                    }
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(viewModel.results) { card in
                            NavigationLink(value: MobileRouteItem(card: card)) {
                                MobilePosterCard(card: card, client: session.makeClient(), width: nil)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(MobileAmbientBackground())
        .navigationTitle("Søk")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $viewModel.query, prompt: "Filmer, serier og skuespillere")
        .onSubmit(of: .search) {
            viewModel.commitRecentSearch(session: session)
        }
        .task {
            viewModel.loadRecentSearches(session: session)
            await viewModel.loadPopularIfNeeded(session: session)
        }
        .task(id: "\(viewModel.trimmedQuery)|\(viewModel.selectedKind.rawValue)|\(viewModel.searchRetryNonce)") {
            await viewModel.handleSearchTrigger(session: session, isActiveTab: true)
        }
    }

    private var recentSearchesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(LunaCopy.searchRecentSectionTitle)
                    .font(LunaTheme.Font.sectionSerif)
                    .foregroundStyle(LunaTheme.linenPrimary)
                Spacer()
                Button {
                    viewModel.clearRecentSearches(session: session)
                } label: {
                    Text("Tøm")
                        .font(LunaTheme.Font.caption)
                        .foregroundStyle(LunaTheme.sandMuted)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Tøm tidligere søk")
            }
            .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(viewModel.recentSearches, id: \.self) { term in
                        MobileFilterPill(title: term, isSelected: false) {
                            viewModel.selectRecentSearch(term, session: session)
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var popularSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(LunaCopy.popularNowTitle)
                .font(LunaTheme.Font.sectionSerif)
                .foregroundStyle(LunaTheme.linenPrimary)
                .padding(.horizontal, 16)

            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(viewModel.popularItems) { card in
                    NavigationLink(value: MobileRouteItem(card: card)) {
                        MobilePosterCard(card: card, client: session.makeClient(), width: nil)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}
