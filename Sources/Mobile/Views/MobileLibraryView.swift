import SwiftUI

struct MobileLibraryView: View {
    let session: AppSessionStore
    @Bindable var viewModel: LibraryViewModel

    @Environment(\.horizontalSizeClass) private var sizeClass

    private var columns: [GridItem] { MobilePosterGrid.columns(for: sizeClass) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(LibraryFilterSection.allCases) { section in
                            MobileFilterPill(
                                title: section.label,
                                isSelected: viewModel.activeSection == section
                            ) {
                                viewModel.activeSection = section
                            }
                        }
                        MobileFilterPill(
                            title: "Skjul sette",
                            isSelected: viewModel.hideWatched
                        ) {
                            viewModel.hideWatched.toggle()
                        }
                    }
                    .padding(.horizontal, 16)
                }

                if viewModel.isLoading && viewModel.activeMediaCards.isEmpty {
                    MobileLoadingView(message: "Laster huskelisten…")
                        .frame(minHeight: 280)
                } else if let err = viewModel.errorMessage, viewModel.activeMediaCards.isEmpty {
                    MobileStateView(
                        title: "Kunne ikke laste huskelisten",
                        message: err,
                        systemImage: "bookmark",
                        retryTitle: "Prøv igjen"
                    ) {
                        Task { await viewModel.loadLibrary(forceNetwork: true, session: session) }
                    }
                    .frame(minHeight: 280)
                } else if viewModel.activeMediaCards.isEmpty {
                    MobileStateView(
                        title: "Ingen titler her ennå",
                        message: "Legg til filmer eller serier i huskelisten for rask tilgang på iPhone og iPad.",
                        systemImage: "bookmark"
                    )
                    .frame(minHeight: 280)
                } else {
                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(viewModel.activeMediaCards) { card in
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
        .background(MobileAmbientBackground())
        .navigationTitle("Huskeliste")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await viewModel.loadLibrary(forceNetwork: true, session: session)
        }
        .task {
            await viewModel.loadLibrary(session: session)
        }
        .onChange(of: session.libraryRefreshNonce) { _, _ in
            Task { await viewModel.loadLibrary(session: session) }
        }
    }
}
