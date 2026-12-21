import SwiftUI

struct MobileBrowseView: View {
    let session: AppSessionStore
    @Bindable var moviesViewModel: CatalogBrowseViewModel
    @Bindable var seriesViewModel: CatalogBrowseViewModel

    @State private var selectedKind: String = "movie"

    private var activeVM: CatalogBrowseViewModel {
        selectedKind == "series" ? seriesViewModel : moviesViewModel
    }

    private let columns = [GridItem(.adaptive(minimum: 118, maximum: 164), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Kategori", selection: $selectedKind) {
                    Text("Filmer").tag("movie")
                    Text("Serier").tag("series")
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        MobileFilterPill(
                            title: "Populært",
                            isSelected: activeVM.selectedSort == "popular"
                        ) {
                            activeVM.selectedSort = "popular"
                            Task { await activeVM.handleActivation(session: session, isActive: true) }
                        }
                        MobileFilterPill(
                            title: "Nyeste",
                            isSelected: activeVM.selectedSort == "newest"
                        ) {
                            activeVM.selectedSort = "newest"
                            Task { await activeVM.handleActivation(session: session, isActive: true) }
                        }
                        MobileFilterPill(
                            title: "Usett",
                            isSelected: activeVM.unwatchedOnly
                        ) {
                            activeVM.unwatchedOnly.toggle()
                            Task { await activeVM.handleActivation(session: session, isActive: true) }
                        }
                        MobileFilterPill(
                            title: "Lokalt",
                            isSelected: activeVM.localOnly
                        ) {
                            activeVM.localOnly.toggle()
                            Task { await activeVM.handleActivation(session: session, isActive: true) }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                if activeVM.isLoading && activeVM.items.isEmpty {
                    MobileLoadingView(message: "Laster katalog…")
                        .frame(minHeight: 280)
                } else if let err = activeVM.errorMessage, activeVM.items.isEmpty {
                    MobileStateView(
                        title: "Kunne ikke laste katalog",
                        message: err,
                        systemImage: "square.grid.2x2",
                        retryTitle: "Prøv igjen"
                    ) {
                        Task { await activeVM.handleActivation(session: session, isActive: true) }
                    }
                    .frame(minHeight: 280)
                } else if activeVM.items.isEmpty {
                    MobileStateView(
                        title: "Ingen titler funnet",
                        message: "Prøv å endre eller slå av filtrene over.",
                        systemImage: "square.grid.2x2"
                    )
                    .frame(minHeight: 280)
                } else {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(activeVM.items) { card in
                            NavigationLink(value: MobileRouteItem(card: card)) {
                                MobilePosterCard(card: card, client: session.makeClient(), width: 120)
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if card.itemId == activeVM.items.last?.itemId {
                                    Task { await activeVM.loadNextPage(session: session) }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)

                    if activeVM.isLoadingMore {
                        ProgressView()
                            .tint(LunaTheme.champagneLight)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(MobileAmbientBackground())
        .navigationTitle("Utforsk")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: selectedKind) {
            await activeVM.handleActivation(session: session, isActive: true)
        }
    }
}
