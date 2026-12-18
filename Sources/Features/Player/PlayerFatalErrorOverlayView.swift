import SwiftUI

/// Centered floating pill showing coalesced discrete seek offset (`−10 s` / `+20 s`) during ring clicks.
struct CoalescedSeekFeedbackPillView: View {
    let deltaSeconds: Double

    var body: some View {
        let rounded = deltaSeconds.isFinite ? deltaSeconds.rounded() : 0
        let secs = Int(exactly: rounded) ?? (rounded >= 0 ? Int.max : Int.min)
        let isForward = secs >= 0
        let displayText = isForward ? "+\(secs) s" : "−\(secs.magnitude) s"

        HStack(spacing: 12) {
            Image(systemName: isForward ? "goforward" : "gobackward")
                .font(LunaTheme.Font.sectionTitle)
                .foregroundStyle(LunaTheme.sandMuted)
            Text(displayText)
                .font(LunaTheme.Font.sectionTitle.monospacedDigit())
                .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .lunaGlassSurface(
            cornerRadius: LunaTokens.Radius.pill,
            tintColor: LunaTheme.surfacePanel,
            opaqueBaseOpacity: 0.88,
            specularOpacity: 0.025,
            borderColor: nil,
            borderGradient: LunaTheme.playerOverlayRimGradient,
            borderWidth: 1.0,
            showsShadow: true,
            clipsContent: true
        )
        .allowsHitTesting(false)
    }
}

/// 100% opaque OLED-safe Lampelys error recovery curtain reusing `PlayerCurtainBackdropView`
/// on startup errors so the background never hard-cuts to flat `#000000`.
struct PlayerFatalErrorOverlayView: View {
    static let cardShadowRadius: CGFloat = 18
    static let cardShadowY: CGFloat = 8
    static let primaryRetryTitle: String = "Prøv igjen"

    private enum FatalErrorAction: Hashable {
        case retry
        case pickSource
        case dismiss
    }

    let message: String
    let canPickSource: Bool
    var isMidStreamFailure: Bool = false
    var showsCurtainBackdrop: Bool = true
    var backdropURL: URL? = nil
    var client: LunaCoreClient? = nil
    let onRetry: () -> Void
    let onPickSource: () -> Void
    let onDismiss: () -> Void

    @FocusState private var focusedButton: FatalErrorAction?
    @Namespace private var errorFocusNamespace

    var body: some View {
        ZStack {
            if showsCurtainBackdrop {
                PlayerCurtainBackdropView(
                    backdropURL: backdropURL,
                    client: client
                )
            } else {
                LunaTheme.canvas.ignoresSafeArea()
            }

            VStack(spacing: 22) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(LunaTheme.Font.largeStatusIcon)
                    .foregroundStyle(LunaTheme.terracottaAlert)

                Text(isMidStreamFailure ? "Avspillingen ble avbrutt" : "Avspilling kunne ikke starte")
                    .font(LunaTheme.Font.pageTitle)
                    .foregroundStyle(LunaTheme.hdrSafeTextPrimary)
                    .multilineTextAlignment(.center)

                Text(message)
                    .font(LunaTheme.Font.body)
                    .lineSpacing(LunaTheme.bodyLineSpacing)
                    .foregroundStyle(LunaTheme.sandMuted.opacity(0.80))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 740)

                HStack(spacing: 16) {
                    LunaPillButton(
                        Self.primaryRetryTitle,
                        systemImage: "arrow.clockwise",
                        prominence: .primary,
                        hdrSafe: true
                    ) {
                        onRetry()
                    }
                    .focused($focusedButton, equals: .retry)
                    .prefersDefaultFocus(true, in: errorFocusNamespace)

                    if canPickSource {
                        LunaPillButton("Velg utgave", systemImage: "film.stack", prominence: .glassPill, hdrSafe: true) {
                            onPickSource()
                        }
                        .focused($focusedButton, equals: .pickSource)
                    }

                    LunaPillButton("Avslutt", systemImage: "xmark", prominence: .glassPill, hdrSafe: true) {
                        onDismiss()
                    }
                    .focused($focusedButton, equals: .dismiss)
                }
                .padding(.top, 8)
            }
            .padding(LunaTokens.Layout.sheetPadding)
            .frame(maxWidth: LunaTokens.Layout.sheetNarrowW)
            .lunaGlassSurface(
                cornerRadius: LunaTokens.Radius.panel,
                tintColor: LunaTheme.surfacePanel,
                opaqueBaseOpacity: LunaGlassStyle.modalBaseOpacity,
                specularOpacity: 0.025,
                borderColor: nil,
                borderGradient: LunaTheme.playerOverlayRimGradient,
                borderWidth: 1.0,
                showsShadow: true,
                clipsContent: true
            )
        }
        .focusScope(errorFocusNamespace)
        .onExitCommand {
            onDismiss()
        }
        .onAppear {
            focusedButton = .retry
        }
        .task(id: message) {
            await Task.yield()
            guard !Task.isCancelled else { return }
            if focusedButton == nil {
                focusedButton = .retry
            }
            for delayNs: UInt64 in [24_000_000, 60_000_000] {
                try? await Task.sleep(nanoseconds: delayNs)
                guard !Task.isCancelled else { return }
                if focusedButton == nil {
                    focusedButton = .retry
                } else {
                    return
                }
            }
        }
    }
}
