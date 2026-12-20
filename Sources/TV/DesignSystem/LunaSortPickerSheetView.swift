import SwiftUI

struct LunaSortOptionItem: Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let subtitle: String?
}

struct LunaSortPickerSheetView: View {
    let subtitle: String
    let options: [LunaSortOptionItem]
    let selectedID: String
    var maxHeight: CGFloat = 680
    let onSelect: (String) -> Void
    let onClose: () -> Void

    @FocusState private var focusedSortID: String?
    @Namespace private var sortSheetNamespace

    var body: some View {
        LunaSheetContainer(
            title: "Sortering",
            subtitle: subtitle,
            width: .narrow,
            maxHeight: maxHeight,
            onClose: onClose
        ) {
            LunaListGroup(showsSurface: false) {
                ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                    let isSelected = option.id == selectedID
                    LunaListRow(
                        title: option.label,
                        subtitle: option.subtitle,
                        isSelected: isSelected,
                        externalIsFocused: focusedSortID == option.id
                    ) {
                        onSelect(option.id)
                    }
                    .focused($focusedSortID, equals: option.id)
                    .prefersDefaultFocus(isSelected, in: sortSheetNamespace)

                    if index < options.count - 1 {
                        LunaListDivider()
                    }
                }
            }
            .padding(.vertical, 4)
            .defaultFocus($focusedSortID, selectedID, priority: .userInitiated)
            .focusScope(sortSheetNamespace)
            .onAppear {
                focusedSortID = selectedID
            }
        }
    }
}
