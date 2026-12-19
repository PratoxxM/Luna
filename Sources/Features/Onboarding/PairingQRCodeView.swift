import CoreGraphics
import CoreImage
import SwiftUI
import Synchronization

enum LunaPairingQRRenderer {
    nonisolated static let champagneForeground = CIColor(
        red: 223.0 / 255.0,
        green: 194.0 / 255.0,
        blue: 140.0 / 255.0,
        alpha: 1.0
    )
    nonisolated static let cardBackground = CIColor(
        red: 23.0 / 255.0,
        green: 18.0 / 255.0,
        blue: 13.0 / 255.0,
        alpha: 1.0
    )

    private static let context = CIContext(options: [.workingColorSpace: NSNull()])
    private static let cache = Mutex<[String: CGImage]>([:])

    nonisolated static func makeCGImage(for payload: String) -> CGImage? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            return nil
        }
        if let hit = cache.withLock({ $0[trimmed] }) {
            return hit
        }
        guard let qrFilter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }
        qrFilter.setValue(data, forKey: "inputMessage")
        qrFilter.setValue("M", forKey: "inputCorrectionLevel")
        guard let rawQR = qrFilter.outputImage else {
            return nil
        }
        guard let colorFilter = CIFilter(name: "CIFalseColor") else {
            return nil
        }
        colorFilter.setValue(rawQR, forKey: "inputImage")
        colorFilter.setValue(champagneForeground, forKey: "inputColor0")
        colorFilter.setValue(cardBackground, forKey: "inputColor1")
        guard let colored = colorFilter.outputImage,
              let cgImage = context.createCGImage(colored, from: colored.extent) else {
            return nil
        }
        cache.withLock { dict in
            if dict.count >= 8 {
                dict.removeAll(keepingCapacity: true)
            }
            dict[trimmed] = cgImage
        }
        return cgImage
    }
}

struct PairingQRCodeTileView: View {
    nonisolated static let labelText: String = "Skann med iPhone"
    nonisolated static let qrPixelSize: CGFloat = 112
    nonisolated static let cardFillColor = Color(red: 23.0 / 255.0, green: 18.0 / 255.0, blue: 13.0 / 255.0)
    nonisolated static let tileHeight: CGFloat = 176

    let approvalURL: URL
    let isExpired: Bool

    var body: some View {
        let qrImage = LunaPairingQRRenderer.makeCGImage(for: approvalURL.absoluteString)
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)

        VStack(spacing: 8) {
            if let qrImage {
                Image(decorative: qrImage, scale: 1.0, orientation: .up)
                    .interpolation(.none)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: Self.qrPixelSize, height: Self.qrPixelSize)
                    .opacity(isExpired ? 0.35 : 1.0)
            } else {
                Image(systemName: "qrcode")
                    .font(LunaTheme.Font.largeStatusIcon)
                    .foregroundStyle(LunaTheme.pairingDigitChampagne.opacity(isExpired ? 0.35 : 0.90))
                    .frame(width: Self.qrPixelSize, height: Self.qrPixelSize)
            }

            Text(Self.labelText)
                .font(LunaTheme.Font.badge)
                .foregroundStyle(LunaTheme.sandMuted.opacity(isExpired ? 0.50 : 0.90))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .frame(height: Self.tileHeight)
        .background {
            ZStack {
                shape.fill(Self.cardFillColor)
                shape.fill(
                    LinearGradient(
                        stops: [
                            .init(color: LunaTheme.warmSpecular.opacity(0.05), location: 0.0),
                            .init(color: .clear, location: 0.48),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .overlay {
            shape
                .strokeBorder(LunaTheme.pairingTileRimGradient, lineWidth: 1.0)
                .allowsHitTesting(false)
        }
        .shadow(color: Color.black.opacity(0.45), radius: 18, x: 0, y: 10)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(Self.labelText): \(approvalURL.absoluteString)")
    }
}
