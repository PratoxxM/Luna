import SwiftUI

/// Single-row dark obsidian inline keyboard strip fitting strictly inside `1740 pt` content width.
struct SearchInlineKeyboardView: View {
    private static let letterKeys = [
        "a", "b", "c", "d", "e", "f", "g", "h", "i", "j",
        "k", "l", "m", "n", "o", "p", "q", "r", "s", "t",
        "u", "v", "w", "x", "y", "z", "æ", "ø", "å",
    ]
    private static let symbolKeys = [
        "0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
        "-", ":", "'", "&",
    ]

    let onAppend: @MainActor (String) -> Void
    let onBackspace: @MainActor () -> Void

    @State private var showNumbers: Bool = false
    @FocusState private var focusedKey: String?

    var body: some View {
        let characterKeys = showNumbers ? Self.symbolKeys : Self.letterKeys

        HStack(spacing: 5) {
            InlineKeyboardButton(
                label: showNumbers ? "ABC" : "123",
                width: showNumbers ? 64 : 58,
                isFocused: focusedKey == "mode-toggle"
            ) {
                showNumbers.toggle()
            }
            .focused($focusedKey, equals: "mode-toggle")

            InlineKeyboardButton(
                label: "MELLOMROM",
                width: 154,
                isFocused: focusedKey == "space"
            ) {
                onAppend(" ")
            }
            .focused($focusedKey, equals: "space")

            ForEach(characterKeys, id: \.self) { char in
                let keyID = "char-\(char)"
                InlineKeyboardButton(
                    label: char,
                    width: 45,
                    isFocused: focusedKey == keyID
                ) {
                    onAppend(char)
                }
                .focused($focusedKey, equals: keyID)
            }

            InlineKeyboardButton(
                systemImage: "delete.left",
                accessibilityLabel: "Slett tegn",
                width: 54,
                isFocused: focusedKey == "backspace"
            ) {
                onBackspace()
            }
            .focused($focusedKey, equals: "backspace")

            if showNumbers {
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, LunaTheme.horizontalGutter)
        .padding(.vertical, 4)
        .focusSection()
    }
}

private struct InlineKeyboardButton: View {
    let label: String?
    let systemImage: String?
    let accessibilityLabel: String
    let width: CGFloat
    let isFocused: Bool
    let action: () -> Void

    init(
        label: String,
        width: CGFloat,
        isFocused: Bool,
        action: @escaping () -> Void
    ) {
        self.label = label
        self.systemImage = nil
        self.accessibilityLabel = label
        self.width = width
        self.isFocused = isFocused
        self.action = action
    }

    init(
        systemImage: String,
        accessibilityLabel: String,
        width: CGFloat,
        isFocused: Bool,
        action: @escaping () -> Void
    ) {
        self.label = nil
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel
        self.width = width
        self.isFocused = isFocused
        self.action = action
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        Button(action: action) {
            Group {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(LunaTheme.Font.badge.weight(.medium))
                } else if let label {
                    Text(label)
                        .font(LunaTheme.Font.badge.weight(.medium))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(isFocused ? LunaTokens.Text.onAccent : LunaTheme.linen)
            .frame(width: width, height: 48)
            .background(
                shape.fill(isFocused ? LunaTheme.amber : LunaTheme.surfaceRaised)
            )
            .overlay(
                shape
                    .strokeBorder(
                        isFocused ? .clear : LunaTheme.warmBorder,
                        lineWidth: 1.0
                    )
                    .allowsHitTesting(false)
            )
            .transaction { $0.animation = nil }
        }
        .lunaChromelessButton(shape)
        .accessibilityLabel(accessibilityLabel)
    }
}
