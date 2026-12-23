import SwiftUI

struct SeriesWatchedConfirmationSheetView: View {
    private enum ConfirmationFocus: Hashable {
        case cancel
        case confirm
    }

    let item: TvItemDetail
    let onConfirm: () -> Void
    let onCancel: () -> Void

    @FocusState private var focusedControl: ConfirmationFocus?
    @Namespace private var confirmationNamespace

    var body: some View {
        let heading = item.watched
            ? "Marker hele serien som usett?"
            : "Marker hele serien som sett?"
        let actionLabel = item.watched
            ? "Marker hele serien som usett"
            : "Marker hele serien som sett"

        LunaSheetContainer(
            title: heading,
            titleUsesSerif: true,
            subtitle: item.title,
            width: .narrow,
            onClose: onCancel
        ) {
            VStack(alignment: .leading, spacing: 20) {
                Text(
                    item.watched
                        ? "Alle episoder i «\(item.title)» blir tilbakestilt som usette."
                        : "Alle tilgjengelige episoder i «\(item.title)» blir markert som sett."
                )
                .lunaEditorialBodyStyle()
                .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 16) {
                    LunaPillButton("Avbryt", prominence: .glassPill) {
                        onCancel()
                    }
                    .focused($focusedControl, equals: .cancel)
                    .prefersDefaultFocus(true, in: confirmationNamespace)

                    LunaPillButton(
                        actionLabel,
                        systemImage: item.watched ? "eye.slash" : "checkmark.circle",
                        prominence: .primary
                    ) {
                        onConfirm()
                    }
                    .focused($focusedControl, equals: .confirm)
                }
                .padding(.top, 4)
            }
            .defaultFocus($focusedControl, .cancel, priority: .userInitiated)
            .focusScope(confirmationNamespace)
            .onAppear {
                focusedControl = .cancel
            }
        }
    }
}
