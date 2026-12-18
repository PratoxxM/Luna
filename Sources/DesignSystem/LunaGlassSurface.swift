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
    let tintColor: Color
    let opaqueBaseOpacity: Double
    let specularOpacity: Double
    let borderColor: Color?
    let borderGradient: LinearGradient?
    let borderWidth: CGFloat
    let showsShadow: Bool
    let clipsContent: Bool
    @ViewBuilder let content: () -> Content

    init(
        cornerRadius: CGFloat = LunaTokens.Radius.panel,
        tintColor: Color = LunaTheme.surfacePanel,
        opaqueBaseOpacity: Double = LunaGlassStyle.cardBaseOpacity,
        specularOpacity: Double = LunaGlassStyle.defaultSpecularOpacity,
        borderColor: Color? = nil,
        borderGradient: LinearGradient? = nil,
        borderWidth: CGFloat = LunaTheme.topLitBorderWidth,
        showsShadow: Bool = true,
        clipsContent: Bool = true,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.tintColor = tintColor
        self.opaqueBaseOpacity = opaqueBaseOpacity
        self.specularOpacity = specularOpacity
        self.borderColor = borderColor
        self.borderGradient = borderGradient
        self.borderWidth = borderWidth
        self.showsShadow = showsShadow
        self.clipsContent = clipsContent
        self.content = content
    }

    var body: some View {
        content()
            .lunaGlassSurface(
                cornerRadius: cornerRadius,
                tintColor: tintColor,
                opaqueBaseOpacity: opaqueBaseOpacity,
                specularOpacity: specularOpacity,
                borderColor: borderColor,
                borderGradient: borderGradient,
                borderWidth: borderWidth,
                showsShadow: showsShadow,
                clipsContent: clipsContent
            )
    }
}

private struct LunaGlassSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let tintColor: Color
    let opaqueBaseOpacity: Double
    let specularOpacity: Double
    let borderColor: Color?
    let borderGradient: LinearGradient?
    let borderWidth: CGFloat
    let showsShadow: Bool
    let clipsContent: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let clampedBaseOpacity = min(1.0, max(0.0, opaqueBaseOpacity))
        let glassBacking = ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(tintColor.opacity(clampedBaseOpacity))
            if specularOpacity > 0 {
                shape.fill(LunaTheme.warmSpecular.opacity(specularOpacity))
            }
        }
        let layered = clipped(content.background(glassBacking), shape: shape)
            .overlay {
                if let borderGradient {
                    shape
                        .strokeBorder(borderGradient, lineWidth: borderWidth)
                        .allowsHitTesting(false)
                } else if let borderColor {
                    shape
                        .strokeBorder(borderColor, lineWidth: borderWidth)
                        .allowsHitTesting(false)
                } else {
                    shape
                        .strokeBorder(LunaTheme.topLitBorderGradient, lineWidth: borderWidth)
                        .allowsHitTesting(false)
                }
            }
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
    /// Applies the Tier 1 top-lit warm glass surface (`#211A14` over `.ultraThinMaterial` + `warmSpecular`).
    func lunaGlassSurface(
        cornerRadius: CGFloat = LunaTokens.Radius.panel,
        tintColor: Color = LunaTheme.surfacePanel,
        opaqueBaseOpacity: Double = LunaGlassStyle.modalBaseOpacity,
        specularOpacity: Double = LunaGlassStyle.defaultSpecularOpacity,
        borderColor: Color? = nil,
        borderGradient: LinearGradient? = nil,
        borderWidth: CGFloat = LunaTheme.topLitBorderWidth,
        showsShadow: Bool = true,
        clipsContent: Bool = true
    ) -> some View {
        modifier(
            LunaGlassSurfaceModifier(
                cornerRadius: cornerRadius,
                tintColor: tintColor,
                opaqueBaseOpacity: opaqueBaseOpacity,
                specularOpacity: specularOpacity,
                borderColor: borderColor,
                borderGradient: borderGradient,
                borderWidth: borderWidth,
                showsShadow: showsShadow,
                clipsContent: clipsContent
            )
        )
    }
}
