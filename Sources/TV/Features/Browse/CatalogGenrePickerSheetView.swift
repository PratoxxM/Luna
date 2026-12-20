import SwiftUI

struct CatalogGenrePickerSheetView: View {
    nonisolated static let gridColumnCount: Int = 3
    nonisolated static let minimumColumnWidth: CGFloat = 280
    nonisolated static let preferredGridWidth: CGFloat = LunaTokens.Layout.sheetWideW - LunaTokens.Layout.sheetPadding * 2
    private static let scrollFadeHeight: CGFloat = 36

    let categoryTitle: String
    let availableGenres: [TvGenreChip]
    var genreCounts: [String: CatalogGenreCount] = [:]
    var allGenresTitleCount: CatalogGenreCount? = nil
    let selectedGenreSlug: String?
    var onLoadCounts: @MainActor () async -> Void = {}
    let onSelectGenre: (String?, String?) -> Void
    let onClose: () -> Void

    @State private var genreScrollPosition = ScrollPosition(idType: String.self)
    @State private var scrollViewportHeight: CGFloat = 0
    @State private var scrollContentHeight: CGFloat = 0
    @FocusState private var focusedSlug: String?
    @Namespace private var genreSheetNamespace

    private let gridColumns = Array(
        repeating: GridItem(.flexible(minimum: minimumColumnWidth), spacing: 18, alignment: .leading),
        count: gridColumnCount
    )

    private var initialFocusSlug: String {
        selectedGenreSlug ?? "__all__"
    }

    private var isScrollable: Bool {
        scrollViewportHeight > 10 && scrollContentHeight > scrollViewportHeight + 2
    }

    private var allGenresSubtitle: String {
        guard let allGenresTitleCount else {
            return "Vis alle titler"
        }
        return allGenresTitleCount.hasMore
            ? "\(allGenresTitleCount.count)+ titler"
            : LunaCopy.titlesCount(allGenresTitleCount.count)
    }

    var body: some View {
        let options = CatalogBrowseViewModel.buildGenreModalOptions(
            from: availableGenres,
            counts: genreCounts.isEmpty ? nil : genreCounts
        )
        let genreCountSubtitle = LunaCopy.plural(
            options.count,
            "tilgjengelig sjanger",
            "tilgjengelige sjangre"
        )

        LunaSheetContainer(
            title: "Velg sjanger",
            titleUsesSerif: true,
            subtitle: genreCountSubtitle,
            trailingMeta: categoryTitle,
            width: .wide,
            maxHeight: 794,
            onClose: onClose
        ) {
            ScrollView(.vertical, showsIndicators: false) {
                LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 14) {
                    let allSelected = selectedGenreSlug == nil
                    LunaSelectableRow(
                        title: "Alle sjangre",
                        subtitle: allGenresSubtitle,
                        isSelected: allSelected,
                        externalIsFocused: focusedSlug == "__all__",
                        usesRestingCardSurface: true
                    ) {
                        onSelectGenre(nil, nil)
                    }
                    .id("__all__")
                    .focused($focusedSlug, equals: "__all__")
                    .prefersDefaultFocus(allSelected, in: genreSheetNamespace)

                    ForEach(options) { option in
                        let isSelected = selectedGenreSlug == option.chip.slug
                        LunaSelectableRow(
                            title: option.localizedLabel,
                            subtitle: option.countSubtitle,
                            isSelected: isSelected,
                            externalIsFocused: focusedSlug == option.chip.slug,
                            usesRestingCardSurface: true
                        ) {
                            onSelectGenre(option.chip.slug, option.localizedLabel)
                        }
                        .id(option.chip.slug)
                        .focused($focusedSlug, equals: option.chip.slug)
                        .prefersDefaultFocus(isSelected, in: genreSheetNamespace)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 6)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { geo in
                    geo.size.height
                } action: { newHeight in
                    if newHeight > 10, abs(scrollContentHeight - newHeight) > 1 {
                        scrollContentHeight = newHeight
                    }
                }
            }
            .frame(idealWidth: Self.preferredGridWidth, maxWidth: .infinity)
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
            .scrollPosition($genreScrollPosition)
            .onAppear {
                focusedSlug = initialFocusSlug
                genreScrollPosition.scrollTo(id: initialFocusSlug, anchor: .center)
            }
            .task {
                await onLoadCounts()
            }
            .defaultFocus($focusedSlug, initialFocusSlug, priority: .userInitiated)
            .focusScope(genreSheetNamespace)
        }
    }
}
