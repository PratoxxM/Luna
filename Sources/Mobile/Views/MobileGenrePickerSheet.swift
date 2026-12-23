import SwiftUI

/// Genre selection with title counts, shared logic with the TV catalog.
struct MobileGenrePickerSheet: View {
    let viewModel: CatalogBrowseViewModel
    let session: AppSessionStore
    let onSelect: (TvGenreChip?) -> Void

    @Environment(\.dismiss) private var dismiss

    private var options: [CatalogGenreModalOption] {
        CatalogBrowseViewModel.buildGenreModalOptions(
            from: viewModel.availableGenres,
            counts: viewModel.genreCounts
        )
    }

    var body: some View {
        NavigationStack {
            List {
                row(title: "Alle sjangre", subtitle: nil, isSelected: viewModel.selectedGenreSlug == nil) {
                    onSelect(nil)
                }
                ForEach(options) { option in
                    row(
                        title: option.localizedLabel,
                        subtitle: option.countSubtitle,
                        isSelected: viewModel.selectedGenreSlug == option.chip.slug
                    ) {
                        onSelect(option.chip)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(LunaTheme.surfacePanel)
            .navigationTitle("Sjanger")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lukk") { dismiss() }
                        .foregroundStyle(LunaTheme.champagneLight)
                }
            }
        }
        .task {
            await viewModel.loadGenreCountsIfNeeded(session: session)
        }
    }

    private func row(
        title: String,
        subtitle: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
            dismiss()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(LunaTheme.linenPrimary)
                    if let subtitle {
                        Text(subtitle)
                            .font(LunaTheme.Font.caption)
                            .foregroundStyle(LunaTheme.sandMuted)
                    }
                }
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(LunaTheme.Font.pillIcon)
                        .foregroundStyle(LunaTheme.champagneLight)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(LunaTheme.surfaceCard)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
