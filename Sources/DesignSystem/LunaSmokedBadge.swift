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
    let isUppercase: Bool
    let baseOpacity: Double
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat
    let tracking: CGFloat

    init(
        text: String,
        dotColor: Color? = nil,
        textColor: Color = LunaTheme.sandMuted,
        cornerRadius: CGFloat = LunaTheme.cinemaTagRadius,
        isCapsule: Bool = false,
        isUppercase: Bool = false,
        baseOpacity: Double = 0.92,
        horizontalPadding: CGFloat = 10,
        verticalPadding: CGFloat = 4,
        tracking: CGFloat = LunaTheme.techBadgeTracking
    ) {
        self.text = text
        self.dotColor = dotColor
        self.textColor = textColor
        self.cornerRadius = cornerRadius
        self.isCapsule = isCapsule
        self.isUppercase = isUppercase
        self.baseOpacity = baseOpacity
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.tracking = tracking
    }

    var body: some View {
        let label = HStack(spacing: 6) {
            if let dotColor {
                Circle()
                    .fill(dotColor)
                    .frame(width: 7, height: 7)
            }
            Text(text)
                .font(LunaTheme.Font.badge.weight(.semibold))
                .tracking(tracking)
                .textCase(isUppercase ? .uppercase : nil)
                .foregroundStyle(textColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)

        if isCapsule {
            label.background(Capsule().fill(LunaTheme.surfaceCard.opacity(baseOpacity)))
        } else {
            label.background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(LunaTheme.surfaceCard.opacity(baseOpacity))
            )
        }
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
                    shape.fill(LunaTheme.surfacePanel.opacity(baseOpacity))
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
    /// Applies the GPU-safe Tier 2 smoked surface (`#211A14` + subtle top-lit edge, zero live blur).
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
