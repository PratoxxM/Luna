import SwiftUI
import UIKit

/// Lampelys dark-surface tvOS text input field that completely eliminates the bright white
/// system `UITextField` focus capsule on tvOS 18–26+, while opening the native full-screen
/// tvOS keyboard, Siri dictation, and iPhone Continuity Keyboard on `Select`.
struct LunaTextField: View {
    let placeholder: String
    @Binding var text: String
    let leadingSystemImage: String?
    let keyboardType: UIKeyboardType
    let returnKeyType: UIReturnKeyType
    let font: SwiftUI.Font
    let minHeight: CGFloat
    let showsCursorWhenFocused: Bool
    let onEditingEnded: (@MainActor () -> Void)?
    let onSubmit: (@MainActor () -> Void)?

    @FocusState private var isDirectFocused: Bool
    @State private var activationNonce: Int = 0
    @State private var isKeyboardPresented: Bool = false

    init(
        _ placeholder: String,
        text: Binding<String>,
        leadingSystemImage: String? = nil,
        keyboardType: UIKeyboardType = .default,
        returnKeyType: UIReturnKeyType = .done,
        font: SwiftUI.Font = LunaTheme.Font.body,
        minHeight: CGFloat = LunaTokens.Layout.controlH,
        showsCursorWhenFocused: Bool = false,
        onEditingEnded: (@MainActor () -> Void)? = nil,
        onSubmit: (@MainActor () -> Void)? = nil
    ) {
        self.placeholder = placeholder
        self._text = text
        self.leadingSystemImage = leadingSystemImage
        self.keyboardType = keyboardType
        self.returnKeyType = returnKeyType
        self.font = font
        self.minHeight = minHeight
        self.showsCursorWhenFocused = showsCursorWhenFocused
        self.onEditingEnded = onEditingEnded
        self.onSubmit = onSubmit
    }

    nonisolated static func resolveSurfaceColor(isFocused: Bool) -> Color {
        isFocused ? LunaTheme.surfaceCard : LunaTheme.surfacePanel
    }

    nonisolated static func resolveBorderColor(isFocused: Bool) -> Color {
        isFocused ? LunaTheme.champagneLight : LunaTheme.controlRestingBorderColor
    }

    var body: some View {
        Button {
            activationNonce &+= 1
        } label: {
            LunaTextFieldLabel(
                placeholder: placeholder,
                text: text,
                leadingSystemImage: leadingSystemImage,
                font: font,
                minHeight: minHeight,
                showsCursorWhenFocused: showsCursorWhenFocused,
                externalFocus: isDirectFocused || isKeyboardPresented
            ) {
                #if os(tvOS)
                HiddenTVKeyboardHost(
                    placeholder: placeholder,
                    text: $text,
                    activationNonce: activationNonce,
                    keyboardType: keyboardType,
                    returnKeyType: returnKeyType,
                    onBeginEditing: {
                        isKeyboardPresented = true
                    },
                    onEndEditing: {
                        isKeyboardPresented = false
                        isDirectFocused = true
                        onEditingEnded?()
                    },
                    onSubmit: {
                        onSubmit?()
                    }
                )
                .frame(width: 2, height: 2)
                .clipped()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                #else
                EmptyView()
                #endif
            }
        }
        .lunaChromelessButton(RoundedRectangle(cornerRadius: LunaTokens.Radius.card, style: .continuous))
        .focused($isDirectFocused)
        .accessibilityLabel(placeholder)
        .accessibilityValue(text)
    }
}

private struct LunaTextFieldLabel<HiddenField: View>: View {
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let placeholder: String
    let text: String
    let leadingSystemImage: String?
    let font: SwiftUI.Font
    let minHeight: CGFloat
    let showsCursorWhenFocused: Bool
    let externalFocus: Bool
    @ViewBuilder let hiddenField: () -> HiddenField

    private var effectiveFocused: Bool {
        isFocused || externalFocus
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: LunaTokens.Radius.card, style: .continuous)

        HStack(spacing: 14) {
            if let leadingSystemImage {
                Image(systemName: leadingSystemImage)
                    .font(LunaTheme.Font.pillIcon)
                    .foregroundStyle(effectiveFocused ? LunaTheme.amber : LunaTheme.muted)
            }

            HStack(spacing: 4) {
                Text(text.isEmpty ? placeholder : text)
                    .font(font)
                    .foregroundStyle(text.isEmpty ? LunaTheme.muted : LunaTheme.linen)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if showsCursorWhenFocused && effectiveFocused {
                    Capsule()
                        .fill(LunaTheme.amber)
                        .frame(width: 2.5, height: 34)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
        .background {
            ZStack {
                hiddenField()
                if effectiveFocused {
                    shape.fill(LunaTheme.controlFocusedGradient)
                } else {
                    shape.fill(LunaTheme.surfacePanel)
                }
            }
        }
        .overlay {
            shape.strokeBorder(
                effectiveFocused ? LunaTheme.specularFocusRimGradient : LunaTheme.controlRestingRimGradient,
                lineWidth: effectiveFocused ? LunaTheme.controlFocusedBorderWidth : LunaTheme.topLitBorderWidth
            )
            .transaction { $0.animation = nil }
        }
        .animation(LunaFocusStyle.spring(reduceMotion: reduceMotion), value: effectiveFocused)
    }
}

#if os(tvOS)
@MainActor
internal final class NonFocusableTVTextField: UITextField {
    override var canBecomeFocused: Bool {
        false
    }
}

@MainActor
private struct HiddenTVKeyboardHost: UIViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let activationNonce: Int
    let keyboardType: UIKeyboardType
    let returnKeyType: UIReturnKeyType
    let onBeginEditing: @MainActor () -> Void
    let onEndEditing: @MainActor () -> Void
    let onSubmit: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> NonFocusableTVTextField {
        let tf = NonFocusableTVTextField(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
        tf.borderStyle = .none
        tf.backgroundColor = .clear
        tf.autocorrectionType = .no
        tf.spellCheckingType = .no
        tf.smartQuotesType = .no
        tf.smartDashesType = .no
        tf.placeholder = placeholder
        tf.text = text
        tf.keyboardType = keyboardType
        tf.returnKeyType = returnKeyType
        tf.autocapitalizationType = .none
        tf.delegate = context.coordinator
        tf.addTarget(context.coordinator, action: #selector(Coordinator.editingChanged(_:)), for: .editingChanged)
        return tf
    }

    func updateUIView(_ uiView: NonFocusableTVTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        if uiView.placeholder != placeholder {
            uiView.placeholder = placeholder
        }
        if uiView.keyboardType != keyboardType {
            uiView.keyboardType = keyboardType
        }
        if uiView.returnKeyType != returnKeyType {
            uiView.returnKeyType = returnKeyType
        }
        if !uiView.isFirstResponder && uiView.text != text {
            uiView.text = text
        }
        if activationNonce != coordinator.appliedActivationNonce {
            coordinator.appliedActivationNonce = activationNonce
            Task { @MainActor [weak uiView, weak coordinator] in
                guard let uiView, let coordinator, uiView.window != nil else { return }
                if uiView.text != coordinator.parent.text {
                    uiView.text = coordinator.parent.text
                }
                _ = uiView.becomeFirstResponder()
                return
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: HiddenTVKeyboardHost
        var appliedActivationNonce: Int

        init(parent: HiddenTVKeyboardHost) {
            self.parent = parent
            self.appliedActivationNonce = parent.activationNonce
        }

        @objc func editingChanged(_ sender: UITextField) {
            let next = sender.text ?? ""
            if parent.text != next {
                parent.text = next
            }
        }

        func textFieldDidBeginEditing(_ textField: UITextField) {
            parent.onBeginEditing()
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            let next = textField.text ?? ""
            if parent.text != next {
                parent.text = next
            }
            parent.onEndEditing()
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            let next = textField.text ?? ""
            if parent.text != next {
                parent.text = next
            }
            textField.resignFirstResponder()
            parent.onSubmit()
            return true
        }
    }
}
#endif
