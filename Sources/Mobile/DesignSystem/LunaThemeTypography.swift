import CoreText
import SwiftUI
import UIKit

extension LunaTheme {
    /// Touch-first iOS/iPadOS typography scale (`LunaTheme.Font`) derived from shared
    /// `LunaTokens.MobileTypography` (`design/tokens.json`), matching every role name used
    /// by shared views while enforcing an `11 pt` minimum floor.
    enum Font {
        static let minimumPointSizeFloor: CGFloat = 11.0

        static let allFixedPointSizes: [(role: String, size: CGFloat)] = [
            ("heroSerif", LunaTokens.MobileTypography.hero),
            ("titleSerif", LunaTokens.MobileTypography.title),
            ("pageTitle", LunaTokens.MobileTypography.title),
            ("sectionTitle", LunaTokens.MobileTypography.heading),
            ("sectionSerif", LunaTokens.MobileTypography.heading),
            ("cardTitle", LunaTokens.MobileTypography.body),
            ("body", LunaTokens.MobileTypography.body),
            ("subtitle", LunaTokens.MobileTypography.callout),
            ("caption", LunaTokens.MobileTypography.caption),
            ("badge", LunaTokens.MobileTypography.micro),
        ]

        // MARK: - Canonical Text Roles

        static var heroSerif: SwiftUI.Font {
            .system(size: LunaTokens.MobileTypography.hero, weight: .semibold, design: .serif)
        }

        static var titleSerif: SwiftUI.Font {
            .system(size: LunaTokens.MobileTypography.title, weight: .semibold, design: .serif)
        }

        static var pageTitle: SwiftUI.Font {
            .system(size: LunaTokens.MobileTypography.title, weight: .semibold)
        }

        static var sectionTitle: SwiftUI.Font {
            .system(size: LunaTokens.MobileTypography.heading, weight: .semibold)
        }

        static var sectionSerif: SwiftUI.Font {
            .system(size: LunaTokens.MobileTypography.heading, weight: .semibold, design: .serif)
        }

        static var cardTitle: SwiftUI.Font {
            .system(size: LunaTokens.MobileTypography.body, weight: .semibold)
        }

        static var body: SwiftUI.Font {
            .system(size: LunaTokens.MobileTypography.body, weight: .regular)
        }

        static var subtitle: SwiftUI.Font {
            .system(size: LunaTokens.MobileTypography.callout, weight: .medium)
        }

        static var caption: SwiftUI.Font {
            .system(size: LunaTokens.MobileTypography.caption, weight: .medium)
        }

        static var badge: SwiftUI.Font {
            .system(size: LunaTokens.MobileTypography.micro, weight: .semibold)
        }

        // MARK: - Brand, Control & Icon Roles

        static var brandSerif: SwiftUI.Font {
            .system(size: 22.0, weight: .semibold, design: .serif)
        }

        static var tabTitle: SwiftUI.Font {
            .system(size: 15.0, weight: .semibold)
        }

        static var pillLabel: SwiftUI.Font {
            .system(size: 14.0, weight: .medium)
        }

        static var compactPillLabel: SwiftUI.Font {
            .system(size: 13.0, weight: .medium)
        }

        static var primaryPlayLabel: SwiftUI.Font {
            .system(size: 16.0, weight: .semibold)
        }

        static var tabIcon: SwiftUI.Font {
            .system(size: 16.0, weight: .medium)
        }

        static var pillIcon: SwiftUI.Font {
            .system(size: 14.0, weight: .semibold)
        }

        static var primaryPlayIcon: SwiftUI.Font {
            .system(size: 16.0, weight: .bold)
        }

        static var listRowIcon: SwiftUI.Font {
            .system(size: 17.0, weight: .medium)
        }

        static var microChevron: SwiftUI.Font {
            .system(size: 11.0, weight: .bold)
        }

        static var cardPlaceholderIcon: SwiftUI.Font {
            .system(size: 24.0, weight: .medium)
        }

        static var largeStatusIcon: SwiftUI.Font {
            .system(size: 40.0, weight: .semibold)
        }

        static var pairingCode: SwiftUI.Font {
            .system(size: 48.0, weight: .semibold, design: .monospaced)
        }

        static var modalTitleSerif: SwiftUI.Font {
            .system(size: LunaTokens.MobileTypography.title, weight: .semibold, design: .serif)
        }

        static var roundedTimeBadge: SwiftUI.Font {
            .system(size: LunaTokens.MobileTypography.micro, weight: .semibold, design: .rounded)
                .monospacedDigit()
        }

        static var iconHelperLabel: SwiftUI.Font {
            .system(size: LunaTokens.MobileTypography.caption, weight: .regular)
        }

        static var monogramSerif: SwiftUI.Font {
            .system(size: 16.0, weight: .semibold, design: .serif)
        }

        static func subtitleSettingsPreviewPointSize(for preset: SubtitleFontSizePreset) -> CGFloat {
            switch preset {
            case .small: return 14.0
            case .normal: return 17.0
            case .large: return 20.0
            }
        }

        static func subtitleCueCTFont(
            descriptor: CTFontDescriptor,
            size pointSize: CGFloat,
            isBold: Bool,
            isItalic: Bool
        ) -> CTFont {
            let clampedSize = max(minimumPointSizeFloor, min(32.0, pointSize * 0.62))
            let ctFont = CTFontCreateWithFontDescriptor(descriptor, clampedSize, nil)
            var desiredTraits: CTFontSymbolicTraits = []
            if isBold { desiredTraits.insert(.boldTrait) }
            if isItalic { desiredTraits.insert(.italicTrait) }
            if !desiredTraits.isEmpty,
               let styled = CTFontCreateCopyWithSymbolicTraits(
                   ctFont,
                   clampedSize,
                   nil,
                   desiredTraits,
                   desiredTraits
               ) {
                return styled
            }
            return ctFont
        }

        static func subtitleCueUIFont(
            descriptor: CTFontDescriptor? = nil,
            size pointSize: CGFloat,
            isBold: Bool = false,
            isItalic: Bool = false
        ) -> UIFont {
            let clampedSize = max(minimumPointSizeFloor, min(32.0, pointSize * 0.62))
            if let descriptor {
                return subtitleCueCTFont(
                    descriptor: descriptor,
                    size: clampedSize,
                    isBold: isBold,
                    isItalic: isItalic
                ) as UIFont
            }
            let base = UIFont.systemFont(ofSize: clampedSize, weight: isBold ? .bold : .semibold)
            if isItalic,
               let italicDescriptor = base.fontDescriptor.withSymbolicTraits(
                   base.fontDescriptor.symbolicTraits.union(.traitItalic)
               ) {
                return UIFont(descriptor: italicDescriptor, size: clampedSize)
            }
            return base
        }
    }
}

extension View {
    func lunaEditorialBodyStyle(opacity: Double = 0.86) -> some View {
        self
            .font(LunaTheme.Font.body)
            .lineSpacing(4.0)
            .foregroundStyle(LunaTheme.linenPrimary.opacity(opacity))
    }
}
