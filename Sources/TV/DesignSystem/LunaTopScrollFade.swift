import SwiftUI

extension View {
    /// Fades rows that scroll up past a locked header. Apply to a `ScrollView` that uses
    /// `.scrollClipDisabled()`: content dissolves across the top edge, while the bleed keeps
    /// focus zoom and glow unclipped on the sides and bottom.
    func lunaTopScrollFade() -> some View {
        modifier(LunaTopScrollFadeModifier())
    }
}

private struct LunaTopScrollFadeModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isScrolled = false

    private static let above: CGFloat = 18
    private static let bleed: CGFloat = 120

    /// At rest the first row sits just below the edge and must stay untouched. Once scrolled, the
    /// longer ramp makes a half-hidden row dissolve instead of looking cut off.
    private var below: CGFloat { isScrolled ? 78 : 12 }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top > 12
            } action: { _, scrolled in
                isScrolled = scrolled
            }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: LunaTheme.pureBlack.opacity(0.16), location: 0.30),
                            .init(color: LunaTheme.pureBlack.opacity(0.70), location: 0.72),
                            .init(color: LunaTheme.pureBlack, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: Self.above + below)
                    LunaTheme.pureBlack
                }
                .padding(.top, -Self.above)
                .padding(.horizontal, -Self.bleed)
                .padding(.bottom, -Self.bleed)
                .animation(LunaFocusStyle.calmEaseOut(duration: 0.22, reduceMotion: reduceMotion), value: isScrolled)
            }
    }
}
