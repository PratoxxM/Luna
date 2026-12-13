import SwiftUI

struct CatalogGenrePickerSheetView: View {
    let categoryTitle: String
    let availableGenres: [TvGenreChip]
    let selectedGenreSlug: String?
    let onSelectGenre: (String?, String?) -> Void
    let onClose: () -> Void

    @FocusState private var focusedSlug: String?
    @Namespace private var genreSheetNamespace

    private var initialFocusSlug: String {
        selectedGenreSlug ?? "__all__"
    }

    var body: some View {
        LunaSheetContainer(
            title: "Velg sjanger",
            subtitle: categoryTitle,
            width: .narrow,
            maxHeight: 740,
            onClose: onClose
        ) {
            ScrollView(.vertical, showsIndicators: false) {
                LunaListGroup(showsSurface: false) {
                    let allSelected = selectedGenreSlug == nil
                    LunaListRow(
                        title: "Alle sjangre",
                        isSelected: allSelected,
                        externalIsFocused: focusedSlug == "__all__"
                    ) {
                        onSelectGenre(nil, nil)
                    }
                    .focused($focusedSlug, equals: "__all__")
                    .prefersDefaultFocus(allSelected, in: genreSheetNamespace)

                    ForEach(availableGenres) { chip in
                        LunaListDivider()

                        let isSelected = selectedGenreSlug == chip.slug
                        let localized = LunaCopy.localizedGenreLabel(chip.label)
                        LunaListRow(
                            title: localized,
                            isSelected: isSelected,
                            externalIsFocused: focusedSlug == chip.slug
                        ) {
                            onSelectGenre(chip.slug, localized)
                        }
                        .focused($focusedSlug, equals: chip.slug)
                        .prefersDefaultFocus(isSelected, in: genreSheetNamespace)
                    }
                }
                .padding(.vertical, 4)
            }
            .defaultFocus($focusedSlug, initialFocusSlug, priority: .userInitiated)
            .focusScope(genreSheetNamespace)
            .onAppear {
                focusedSlug = initialFocusSlug
            }
        }
    }
}
