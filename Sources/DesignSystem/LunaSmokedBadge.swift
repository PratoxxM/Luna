import SwiftUI

/// Tier 2 lightweight smoked glass badge & pill surface (zero `.ultraThinMaterial`)
/// engineered for locked 60 fps scrolling inside `LazyVGrid` and `LazyHStack` containers.
struct LunaSmokedBadge: View {
    nonisolated static let defaultBaseOpacity: Double = 0.78
    nonisolated static let defaultSpecularOpacity: Double = 0.07

    let text: String
    let dotColor: Color?
    let textColor: Color
    let cornerRadius: CGFloat
    let isCapsule: Bool
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat
    let tracking: CGFloat

    init(
        text: String,
        dotColor: Color? = nil,
        textColor: Color = LunaTheme.linenPrimary,
        cornerRadius: CGFloat = 10,
        isCapsule: Bool = false,
        horizontalPadding: CGFloat = 11,
        verticalPadding: CGFloat = 5,
        tracking: CGFloat = LunaTheme.techBadgeTracking
    ) {
        self.text = text
        self.dotColor = dotColor
        self.textColor = textColor
        self.cornerRadius = cornerRadius
        self.isCapsule = isCapsule
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.tracking = tracking
    }

    var body: some View {
        HStack(spacing: 7) {
            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 8, height: 8)
            }
            Text(text)
                .font(LunaTheme.Font.badge.weight(.semibold))
                .tracking(tracking)
                .foregroundStyle(textColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .lunaSmokedSurface(
            cornerRadius: cornerRadius,
            isCapsule: isCapsule
        )
    }
}

private struct LunaSmokedSurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let isCapsule: Bool
    let baseOpacity: Double
    let specularOpacity: Double

    @ViewBuilder
    func body(content: Content) -> some View {
        if isCapsule {
            apply(content: content, shape: Capsule())
        } else {
            apply(content: content, shape: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    private func apply<S: InsettableShape>(content: Content, shape: S) -> some View {
        content
            .background(
                ZStack {
                    shape.fill(LunaTheme.espressoBase.opacity(baseOpacity))
                    shape.fill(LunaTheme.warmSpecular.opacity(specularOpacity))
                }
            )
            .overlay(
                shape
                    .strokeBorder(
                        LunaTheme.topLitBorderGradient,
                        lineWidth: LunaTheme.topLitBorderWidth
                    )
                    .allowsHitTesting(false)
            )
    }
}

extension View {
    /// Applies the GPU-safe Tier 2 smoked surface (`espressoBase 0.78` + `warmSpecular 0.07` + `0.8 pt` top-lit border, zero live blur).
    func lunaSmokedSurface(
        cornerRadius: CGFloat = 10,
        isCapsule: Bool = false,
        baseOpacity: Double = LunaSmokedBadge.defaultBaseOpacity,
        specularOpacity: Double = LunaSmokedBadge.defaultSpecularOpacity
    ) -> some View {
        modifier(
            LunaSmokedSurfaceModifier(
                cornerRadius: cornerRadius,
                isCapsule: isCapsule,
                baseOpacity: baseOpacity,
                specularOpacity: specularOpacity
            )
        )
    }
}
