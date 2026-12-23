import SwiftUI

extension View {
    /// Fades rows that scroll up past a locked header. Apply to a `ScrollView` that uses
    /// `.scrollClipDisabled()`: content dissolves across the top edge, while the bleed keeps
    /// focus zoom and glow unclipped on the sides and bottom.
    func lunaTopScrollFade(above: CGFloat = 28, below: CGFloat = 12, bleed: CGFloat = 120) -> some View {
        mask {
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [.clear, LunaTheme.pureBlack],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: above + below)
                LunaTheme.pureBlack
            }
            .padding(.top, -above)
            .padding(.horizontal, -bleed)
            .padding(.bottom, -bleed)
        }
    }
}
