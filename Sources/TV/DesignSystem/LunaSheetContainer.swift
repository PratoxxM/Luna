import SwiftUI

enum LunaSheetWidth: Sendable {
    case narrow
    case wide

    var maxWidth: CGFloat {
        switch self {
        case .narrow: return LunaTokens.Layout.sheetNarrowW
        case .wide: return LunaTokens.Layout.sheetWideW
        }
    }
}

/// Canonical Warm Boutique Cinema modal sheet container (`880 pt` narrow / `1240 pt` wide, `48 pt` padding,
/// Tier 1 `LunaGlassSurface` with `0.90` espresso base over `.ultraThinMaterial`, zero flat borders or dividers).
struct LunaSheetContainer<Content: View>: View {
    let title: String
    let titleUsesSerif: Bool
    let subtitle: String?
    let trailingMeta: String?
    let width: LunaSheetWidth
    let maxHeight: CGFloat?
    let onClose: (() -> Void)?
    @ViewBuilder let content: () -> Content

    init(
        title: String,
        titleUsesSerif: Bool = false,
        subtitle: String? = nil,
        trailingMeta: String? = nil,
        width: LunaSheetWidth = .narrow,
        maxHeight: CGFloat? = nil,
        onClose: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.titleUsesSerif = titleUsesSerif
        self.subtitle = subtitle
        self.trailingMeta = trailingMeta
        self.width = width
        self.maxHeight = maxHeight
        self.onClose = onClose
        self.content = content
    }

    nonisolated static func resolveTitleFont(usesSerif: Bool) -> SwiftUI.Font {
        usesSerif ? LunaTheme.Font.modalTitleSerif : LunaTheme.Font.pageTitle
    }

    var body: some View {
        ZStack {
            Color(red: 8.0 / 255.0, green: 6.0 / 255.0, blue: 5.0 / 255.0)
                .opacity(0.84)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title)
                            .font(Self.resolveTitleFont(usesSerif: titleUsesSerif))
                            .foregroundStyle(LunaTheme.linenPrimary)
                            .lineLimit(2)

                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle)
                                .font(LunaTheme.Font.subtitle)
                                .foregroundStyle(LunaTheme.sandMuted.opacity(0.72))
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }

                    Spacer(minLength: 16)

                    if let trailingMeta, !trailingMeta.isEmpty {
                        Text(trailingMeta)
                            .font(LunaTheme.Font.caption.monospacedDigit())
                            .foregroundStyle(LunaTheme.sandMuted.opacity(0.72))
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, LunaTokens.Layout.sheetPadding)
                .padding(.top, LunaTokens.Layout.sheetPadding)
                .padding(.bottom, LunaTokens.Layout.blockGap * 0.5)

                content()
                    .padding(.top, LunaTokens.Layout.blockGap * 0.5)
                    .padding(.horizontal, LunaTokens.Layout.sheetPadding)
                    .padding(.bottom, LunaTokens.Layout.sheetPadding)
                    .clipped()
            }
            .frame(maxWidth: width.maxWidth, maxHeight: maxHeight, alignment: .topLeading)
            .lunaGlassSurface(
                cornerRadius: LunaTokens.Radius.panel,
                tintColor: LunaTheme.surfacePanel,
                opaqueBaseOpacity: LunaGlassStyle.modalBaseOpacity,
                specularOpacity: 0.03,
                borderColor: nil,
                borderGradient: LunaTheme.modalShellRimGradient,
                borderWidth: 1.0,
                showsShadow: true,
                clipsContent: true
            )
            .padding(.horizontal, LunaTheme.horizontalGutter)
            .padding(.vertical, LunaTokens.Layout.safeBottom)
        }
        .presentationBackground(.clear)
        .onExitCommand {
            onClose?()
        }
    }
}

extension View {
    /// Backward-compatible wrapper routing legacy `.lunaCinemaGlassSurface(...)` callers
    /// directly onto the Tier 1 `LunaGlassSurface` pipeline.
    func lunaCinemaGlassSurface(
        fill: Color = LunaTheme.cinemaGlass,
        cornerRadius: CGFloat = LunaTokens.Radius.panel,
        topEdgeColor: Color = LunaTheme.warmSpecular.opacity(0.15),
        sideEdgeColor: Color = LunaTheme.warmSpecular.opacity(0.02),
        shadowColor: Color? = nil,
        shadowRadius: CGFloat = 0,
        shadowY: CGFloat = 0,
        clipsContent: Bool = false
    ) -> some View {
        lunaGlassSurface(
            cornerRadius: cornerRadius,
            opaqueBaseOpacity: LunaGlassStyle.modalBaseOpacity,
            showsShadow: shadowColor != nil,
            clipsContent: clipsContent
        )
    }
}
