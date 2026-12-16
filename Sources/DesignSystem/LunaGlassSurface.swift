import SwiftUI

enum LunaGlassStyle {
    nonisolated static let cardBaseOpacity: Double = 0.66
    nonisolated static let modalBaseOpacity: Double = 0.90
    nonisolated static let defaultSpecularOpacity: Double = 0.055
}

/// Tier 1 warm top-lit glass surface (`LunaGlassSurface`) reserved strictly for modals,
/// popovers, settings cards, onboarding code panels, and OSD overlays.
/// Places `.ultraThinMaterial` at the bottom blur layer and paints `espressoBase` + `warmSpecular`
/// on top so system material never casts a cold gray tint.
struct LunaGlassSurface<Content: View>: View {
    let cornerRadius: CGFloat
    let opaqueBaseOpacity: Double
    let specularOpacity: Double
    let showsShadow: Bool
    let clipsContent: Bool
    @ViewBuilder let content: () -> Content

    init(
        cornerRadius: CGFloat = LunaTokens.Radius.panel,
        opaqueBaseOpacity: Double = LunaGlassStyle.cardBaseOpacity,
        specularOpacity: Double = LunaGlassStyle.defaultSpecularOpacity,
        showsShadow: Bool = true,
        clipsContent: Bool = true,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.opaqueBaseOpacity = opaqueBaseOpacity
        self.specularOpacity = specularOpacity
        self.showsShadow = showsShadow
        self.clipsContent = clipsContent
        self.content = content
    }

    var body: some View {
        content()
            .lunaGlassSurface(
                cornerRadius: cornerRadius,
                opaqueBaseOpacity: opaqueBaseOpacity,
                specularOpacity: specularOpacity,
                showsShadow: showsShadow,
                clipsContent: clipsContent
            )
    }
}

private struct LunaGlassSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let opaqueBaseOpacity: Double
    let specularOpacity: Double
    let showsShadow: Bool
    let clipsContent: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let clampedBaseOpacity = min(1.0, max(0.0, opaqueBaseOpacity))
        let glassBacking = ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(LunaTheme.espressoBase.opacity(clampedBaseOpacity))
            shape.fill(LunaTheme.warmSpecular.opacity(specularOpacity))
        }
        let layered = clipped(content.background(glassBacking), shape: shape)
            .overlay(
                shape
                    .strokeBorder(
                        LunaTheme.topLitBorderGradient,
                        lineWidth: LunaTheme.topLitBorderWidth
                    )
                    .allowsHitTesting(false)
            )
        if showsShadow {
            layered.shadow(
                color: Color.black.opacity(0.55),
                radius: 22,
                x: 0,
                y: 12
            )
        } else {
            layered
        }
    }

    @ViewBuilder
    private func clipped<V: View>(_ view: V, shape: RoundedRectangle) -> some View {
        if clipsContent {
            view.clipShape(shape)
        } else {
            view
        }
    }
}

extension View {
    /// Applies the Tier 1 top-lit warm glass surface (`espressoBase` over `.ultraThinMaterial` + `warmSpecular` + `0.8 pt` top edge).
    func lunaGlassSurface(
        cornerRadius: CGFloat = LunaTokens.Radius.panel,
        opaqueBaseOpacity: Double = LunaGlassStyle.modalBaseOpacity,
        specularOpacity: Double = LunaGlassStyle.defaultSpecularOpacity,
        showsShadow: Bool = true,
        clipsContent: Bool = true
    ) -> some View {
        modifier(
            LunaGlassSurfaceModifier(
                cornerRadius: cornerRadius,
                opaqueBaseOpacity: opaqueBaseOpacity,
                specularOpacity: specularOpacity,
                showsShadow: showsShadow,
                clipsContent: clipsContent
            )
        )
    }
}
