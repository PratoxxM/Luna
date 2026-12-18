import SwiftUI

enum LunaToastTone: Sendable {
    case ok
    case warn
    case danger

    var dotColor: Color {
        switch self {
        case .ok: return LunaTheme.statusOk
        case .warn: return LunaTheme.warn
        case .danger: return LunaTheme.danger
        }
    }
}

/// Left-aligned loading row positioned along the `90 pt` grid axis.
struct LunaLoadingRow: View {
    let message: String

    init(message: String) {
        self.message = message
    }

    var body: some View {
        HStack(spacing: 16) {
            ProgressView()
            Text(message)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.muted)
                .lineLimit(1)
        }
        .padding(.vertical, 48)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Left-aligned empty state with calm `64 pt` crescent mark, `pageTitle` headline,
/// zero explanatory paragraphs, and at most one secondary action button.
struct LunaEmptyState<FocusValue: Hashable>: View {
    let headline: String
    let actionTitle: String?
    let actionSymbol: String?
    let actionProminence: LunaButtonProminence
    let onAction: (() -> Void)?
    private let boolFocusBinding: FocusState<Bool>.Binding?
    private let valueFocusBinding: FocusState<FocusValue?>.Binding?
    private let focusValue: FocusValue?
    private let defaultFocusNamespace: Namespace.ID?

    init(
        headline: String,
        actionTitle: String? = nil,
        actionSymbol: String? = nil,
        actionProminence: LunaButtonProminence = .glassPill,
        focused binding: FocusState<FocusValue?>.Binding,
        equals focusValue: FocusValue,
        defaultFocusNamespace: Namespace.ID? = nil,
        onAction: (() -> Void)? = nil
    ) {
        self.headline = headline
        self.actionTitle = actionTitle
        self.actionSymbol = actionSymbol
        self.actionProminence = actionProminence
        self.boolFocusBinding = nil
        self.valueFocusBinding = binding
        self.focusValue = focusValue
        self.defaultFocusNamespace = defaultFocusNamespace
        self.onAction = onAction
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            LunaCrescentMarkView(size: 64, color: LunaTheme.moonlight.opacity(0.50), sculpted: false)

            Text(headline)
                .font(LunaTheme.Font.pageTitle)
                .foregroundStyle(LunaTheme.linen)
                .fixedSize(horizontal: false, vertical: true)

            if let actionTitle, let onAction {
                LunaPillButton(
                    actionTitle,
                    systemImage: actionSymbol,
                    prominence: actionProminence
                ) {
                    onAction()
                }
                .applyLunaStateFocus(
                    boolBinding: boolFocusBinding,
                    valueBinding: valueFocusBinding,
                    focusValue: focusValue,
                    defaultFocusNamespace: defaultFocusNamespace
                )
            }
        }
        .padding(.vertical, 48)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension LunaEmptyState where FocusValue == Bool {
    init(
        headline: String,
        actionTitle: String? = nil,
        actionSymbol: String? = nil,
        actionProminence: LunaButtonProminence = .glassPill,
        defaultFocusNamespace: Namespace.ID? = nil,
        onAction: (() -> Void)? = nil
    ) {
        self.headline = headline
        self.actionTitle = actionTitle
        self.actionSymbol = actionSymbol
        self.actionProminence = actionProminence
        self.boolFocusBinding = nil
        self.valueFocusBinding = nil
        self.focusValue = nil
        self.defaultFocusNamespace = defaultFocusNamespace
        self.onAction = onAction
    }

    init(
        headline: String,
        actionTitle: String? = nil,
        actionSymbol: String? = nil,
        actionProminence: LunaButtonProminence = .glassPill,
        focused binding: FocusState<Bool>.Binding,
        defaultFocusNamespace: Namespace.ID? = nil,
        onAction: (() -> Void)? = nil
    ) {
        self.headline = headline
        self.actionTitle = actionTitle
        self.actionSymbol = actionSymbol
        self.actionProminence = actionProminence
        self.boolFocusBinding = binding
        self.valueFocusBinding = nil
        self.focusValue = nil
        self.defaultFocusNamespace = defaultFocusNamespace
        self.onAction = onAction
    }
}

/// Left-aligned inline error with calm `8 pt` coral dot, warm `linen` body copy (never red text),
/// and a single focusable secondary retry pill.
struct LunaInlineError<FocusValue: Hashable>: View {
    let message: String
    let retryTitle: String
    let onRetry: () -> Void
    private let boolFocusBinding: FocusState<Bool>.Binding?
    private let valueFocusBinding: FocusState<FocusValue?>.Binding?
    private let focusValue: FocusValue?
    private let defaultFocusNamespace: Namespace.ID?

    init(
        message: String,
        retryTitle: String = "Prøv igjen",
        focused binding: FocusState<FocusValue?>.Binding,
        equals focusValue: FocusValue,
        defaultFocusNamespace: Namespace.ID? = nil,
        onRetry: @escaping () -> Void
    ) {
        self.message = message
        self.retryTitle = retryTitle
        self.boolFocusBinding = nil
        self.valueFocusBinding = binding
        self.focusValue = focusValue
        self.defaultFocusNamespace = defaultFocusNamespace
        self.onRetry = onRetry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 12) {
                Circle()
                    .fill(LunaTheme.coral)
                    .frame(width: 8, height: 8)
                Text(message)
                    .font(LunaTheme.Font.body)
                    .foregroundStyle(LunaTheme.linen)
                    .fixedSize(horizontal: false, vertical: true)
            }

            LunaPillButton(retryTitle, systemImage: "arrow.clockwise", prominence: .glassPill) {
                onRetry()
            }
            .applyLunaStateFocus(
                boolBinding: boolFocusBinding,
                valueBinding: valueFocusBinding,
                focusValue: focusValue,
                defaultFocusNamespace: defaultFocusNamespace
            )
        }
        .padding(.vertical, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension LunaInlineError where FocusValue == Bool {
    init(
        message: String,
        retryTitle: String = "Prøv igjen",
        defaultFocusNamespace: Namespace.ID? = nil,
        onRetry: @escaping () -> Void
    ) {
        self.message = message
        self.retryTitle = retryTitle
        self.boolFocusBinding = nil
        self.valueFocusBinding = nil
        self.focusValue = nil
        self.defaultFocusNamespace = defaultFocusNamespace
        self.onRetry = onRetry
    }

    init(
        message: String,
        retryTitle: String = "Prøv igjen",
        focused binding: FocusState<Bool>.Binding,
        defaultFocusNamespace: Namespace.ID? = nil,
        onRetry: @escaping () -> Void
    ) {
        self.message = message
        self.retryTitle = retryTitle
        self.boolFocusBinding = binding
        self.valueFocusBinding = nil
        self.focusValue = nil
        self.defaultFocusNamespace = defaultFocusNamespace
        self.onRetry = onRetry
    }
}

private extension View {
    @ViewBuilder
    func applyLunaStateFocus<FocusValue: Hashable>(
        boolBinding: FocusState<Bool>.Binding?,
        valueBinding: FocusState<FocusValue?>.Binding?,
        focusValue: FocusValue?,
        defaultFocusNamespace: Namespace.ID?
    ) -> some View {
        if let valueBinding, let focusValue {
            if let defaultFocusNamespace {
                self
                    .focused(valueBinding, equals: focusValue)
                    .prefersDefaultFocus(true, in: defaultFocusNamespace)
            } else {
                self.focused(valueBinding, equals: focusValue)
            }
        } else if let boolBinding {
            if let defaultFocusNamespace {
                self
                    .focused(boolBinding)
                    .prefersDefaultFocus(true, in: defaultFocusNamespace)
            } else {
                self.focused(boolBinding)
            }
        } else if let defaultFocusNamespace {
            self.prefersDefaultFocus(true, in: defaultFocusNamespace)
        } else {
            self
        }
    }
}

/// Borderless bottom-left transient toast capsule (`x = 90`, `bottom = 60`), avoiding top bar & shelf headers.
private struct LunaToast: View {
    let message: String
    let tone: LunaToastTone

    init(message: String, tone: LunaToastTone = .danger) {
        self.message = message
        self.tone = tone
    }

    nonisolated static func shouldDisplayMessage(_ message: String?) -> Bool {
        guard let message else { return false }
        return !message.isEmpty
    }

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(tone.dotColor)
                .frame(width: 8, height: 8)
            Text(message)
                .font(LunaTheme.Font.subtitle)
                .foregroundStyle(LunaTheme.linen)
                .lineLimit(2)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(LunaTheme.cinemaGlass, in: Capsule())
        .shadow(color: LunaTheme.pureBlack.opacity(0.55), radius: 20, x: 0, y: 8)
        .allowsHitTesting(false)
    }
}

extension View {
    func lunaBottomToast(message: String?, tone: LunaToastTone = .danger) -> some View {
        overlay(alignment: .bottomLeading) {
            if LunaToast.shouldDisplayMessage(message), let message {
                LunaToast(message: message, tone: tone)
                    .padding(.leading, LunaTheme.horizontalGutter)
                    .padding(.bottom, LunaTokens.Layout.safeBottom)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
    }

    func lunaBottomToast(
        message: Binding<String?>,
        tone: LunaToastTone = .danger,
        autoClearNanoseconds: UInt64 = 4_000_000_000
    ) -> some View {
        lunaBottomToast(message: message.wrappedValue, tone: tone)
            .task(id: message.wrappedValue) {
                guard let active = message.wrappedValue, !active.isEmpty else { return }
                try? await Task.sleep(nanoseconds: autoClearNanoseconds)
                guard !Task.isCancelled, message.wrappedValue == active else { return }
                message.wrappedValue = nil
            }
    }
}

/// Unified top HDR-comfortable player status capsule replacing competing banner/toast overlays.
struct PlayerStatusPill: View {
    let message: String
    let tone: LunaToastTone
    let showsSpinner: Bool
    let isNerdHUDVisible: Bool

    init(
        message: String,
        tone: LunaToastTone = .ok,
        showsSpinner: Bool = false,
        isNerdHUDVisible: Bool = false
    ) {
        self.message = message
        self.tone = tone
        self.showsSpinner = showsSpinner
        self.isNerdHUDVisible = isNerdHUDVisible
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if isNerdHUDVisible {
                    Spacer(minLength: 0)
                }

                HStack(spacing: 12) {
                    if showsSpinner {
                        ProgressView()
                    } else {
                        Circle()
                            .fill(tone.dotColor)
                            .frame(width: 8, height: 8)
                    }

                    Text(message)
                        .font(LunaTheme.Font.subtitle)
                        .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .lunaGlassSurface(
                    cornerRadius: LunaTokens.Radius.pill,
                    tintColor: LunaTheme.surfacePanel,
                    opaqueBaseOpacity: 0.90,
                    specularOpacity: 0.025,
                    borderColor: nil,
                    borderGradient: LunaTheme.playerOverlayRimGradient,
                    borderWidth: 1.0,
                    showsShadow: true,
                    clipsContent: true
                )
            }
            .padding(.horizontal, LunaTheme.horizontalGutter)
            .padding(.top, LunaTokens.Layout.safeTop)

            Spacer(minLength: 0)
        }
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity,
            alignment: isNerdHUDVisible ? .topTrailing : .top
        )
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
