import SwiftUI
import LunaEngine

/// Compact live cinematic subtitle preview strip displayed at the top of `Innstillinger → Undertekster`
/// (`Utseende` panel) so `Kveldslys`, `Tekststørrelse`, and `Tekstbakgrunn` changes render immediately
/// against both dark and bright cinema tones.
struct SettingsSubtitlePreviewStripView: View {
    nonisolated static let samplePreviewText: String = "Slik ser underteksten ut i både mørke og lyse scener."
    nonisolated static let stripHeight: CGFloat = 82.0
    nonisolated static let cornerRadius: CGFloat = 12.0

    nonisolated static func previewPointSize(for preset: SubtitleFontSizePreset) -> CGFloat {
        LunaTheme.Font.subtitleSettingsPreviewPointSize(for: preset)
    }

    let comfort: ComfortPreferences
    var roomProfile: LunaRoomProfile = .standard
    var dynamicRangeState: LunaDynamicRangeState = .confirmed(.sdr)

    var body: some View {
        let boxAlpha = comfort.subtitleBoxOpacity.alpha
        let luminanceSpec = LunaSubtitleLuminancePolicy.resolve(
            dynamicRange: dynamicRangeState,
            roomProfile: roomProfile,
            preset: comfort.hdrSubtitlePreset.lunaPreset
        )
        let styled = SubtitleOverlayView.makePlainStyledPair(
            Self.samplePreviewText,
            pointSize: Self.previewPointSize(for: comfort.subtitleFontSize),
            luminanceSpec: luminanceSpec,
            applyOutline: boxAlpha == 0
        )
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)

        ZStack {
            HStack(spacing: 0) {
                LinearGradient(
                    colors: [
                        Color(red: 19.0 / 255.0, green: 23.0 / 255.0, blue: 34.0 / 255.0),
                        Color(red: 28.0 / 255.0, green: 35.0 / 255.0, blue: 48.0 / 255.0),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                LinearGradient(
                    colors: [
                        Color(red: 191.0 / 255.0, green: 169.0 / 255.0, blue: 134.0 / 255.0),
                        Color(red: 158.0 / 255.0, green: 137.0 / 255.0, blue: 104.0 / 255.0),
                    ],
                    startPoint: .topTrailing,
                    endPoint: .bottomLeading
                )
            }

            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.44),
                    .init(color: LunaTheme.pureBlack.opacity(0.24), location: 0.50),
                    .init(color: .clear, location: 0.56),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )

            LinearGradient(
                stops: [
                    .init(color: LunaTheme.pureBlack.opacity(0.18), location: 0.0),
                    .init(color: .clear, location: 0.35),
                    .init(color: LunaTheme.pureBlack.opacity(0.24), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            Group {
                if boxAlpha > 0 {
                    SubtitleCueLabelView(fillAttributedText: styled.fill, outlineAttributedText: nil)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 5)
                        .background {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(LunaTheme.pureBlack.opacity(boxAlpha))
                        }
                } else {
                    SubtitleCueLabelView(
                        fillAttributedText: styled.fill,
                        outlineAttributedText: styled.outline
                    )
                    .padding(.horizontal, 8)
                }
            }
            .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.stripHeight)
        .clipShape(shape)
        .overlay {
            shape
                .strokeBorder(LunaTheme.controlRestingRimGradient, lineWidth: LunaTheme.topLitBorderWidth)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, LunaTokens.Layout.listRowPadX)
        .padding(.top, 16)
        .padding(.bottom, 16)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Forhåndsvisning av undertekst: \(Self.samplePreviewText)")
    }
}
