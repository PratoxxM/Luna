import CoreText
import SwiftUI
import UIKit

extension LunaTheme {
    /// Standardized 10-foot tvOS typography scale & UI role tokens (`LunaTheme.Font`).
    /// Contains 9 canonical text roles plus dedicated brand, pill-label & icon roles,
    /// every one strictly at or above `22 pt` (`badge` floor).
    enum Font {
        static let minimumPointSizeFloor: CGFloat = 22.0

        static let allFixedPointSizes: [(role: String, size: CGFloat)] = [
            ("heroSerif", LunaTokens.Typography.heroSerif),
            ("titleSerif", LunaTokens.Typography.titleSerif),
            ("pageTitle", LunaTokens.Typography.pageTitle),
            ("sectionTitle", LunaTokens.Typography.sectionTitle),
            ("sectionSerif", LunaTokens.Typography.sectionTitle),
            ("cardTitle", LunaTokens.Typography.cardTitle),
            ("body", LunaTokens.Typography.body),
            ("subtitle", LunaTokens.Typography.subtitle),
            ("caption", LunaTokens.Typography.caption),
            ("badge", LunaTokens.Typography.badge),
            ("brandSerif", 30.0),
            ("tabTitle", 26.0),
            ("pillLabel", 25.0),
            ("compactPillLabel", 23.0),
            ("primaryPlayLabel", 28.0),
            ("tabIcon", 24.0),
            ("pillIcon", 22.0),
            ("primaryPlayIcon", 24.0),
            ("listRowIcon", 24.0),
            ("microChevron", LunaTokens.Typography.badge),
            ("cardPlaceholderIcon", 36.0),
            ("largeStatusIcon", 52.0),
            ("pairingCode", 88.0),
            ("modalTitleSerif", LunaTokens.Typography.titleSerif),
            ("roundedTimeBadge", LunaTokens.Typography.badge),
            ("iconHelperLabel", LunaTokens.Typography.badge),
            ("monogramSerif", 22.0),
        ]

        // MARK: - 9 Canonical Text Roles

        static var heroSerif: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.heroSerif,
                weight: .semibold,
                design: .serif
            )
        }

        static var titleSerif: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.titleSerif,
                weight: .semibold,
                design: .serif
            )
        }

        static var pageTitle: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.pageTitle,
                weight: .semibold
            )
        }

        static var sectionTitle: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.sectionTitle,
                weight: .semibold
            )
        }

        static var sectionSerif: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.sectionTitle,
                weight: .semibold,
                design: .serif
            )
        }

        static var cardTitle: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.cardTitle,
                weight: .semibold
            )
        }

        static var body: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.body,
                weight: .regular
            )
        }

        static var subtitle: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.subtitle,
                weight: .medium
            )
        }

        static var caption: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.caption,
                weight: .medium
            )
        }

        static var badge: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.badge,
                weight: .semibold
            )
        }

        // MARK: - Brand, Pill Label & Icon Roles

        static var brandSerif: SwiftUI.Font {
            .system(
                size: 30,
                weight: .semibold,
                design: .serif
            )
        }

        static var tabTitle: SwiftUI.Font {
            .system(
                size: 26,
                weight: .semibold
            )
        }

        static var pillLabel: SwiftUI.Font {
            .system(
                size: 25,
                weight: .medium
            )
        }

        static var compactPillLabel: SwiftUI.Font {
            .system(
                size: 23,
                weight: .medium
            )
        }

        static var primaryPlayLabel: SwiftUI.Font {
            .system(
                size: 28,
                weight: .semibold
            )
        }

        static var tabIcon: SwiftUI.Font {
            .system(
                size: 24,
                weight: .medium
            )
        }

        static var pillIcon: SwiftUI.Font {
            .system(
                size: 22,
                weight: .semibold
            )
        }

        static var primaryPlayIcon: SwiftUI.Font {
            .system(
                size: 24,
                weight: .bold
            )
        }

        static var listRowIcon: SwiftUI.Font {
            .system(
                size: 24,
                weight: .medium
            )
        }

        static var microChevron: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.badge,
                weight: .bold
            )
        }

        static var cardPlaceholderIcon: SwiftUI.Font {
            .system(
                size: 36,
                weight: .medium
            )
        }

        static var largeStatusIcon: SwiftUI.Font {
            .system(
                size: 52,
                weight: .semibold
            )
        }

        static var pairingCode: SwiftUI.Font {
            .system(
                size: 88,
                weight: .semibold,
                design: .monospaced
            )
        }

        static var modalTitleSerif: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.titleSerif,
                weight: .semibold,
                design: .serif
            )
        }

        static var roundedTimeBadge: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.badge,
                weight: .semibold,
                design: .rounded
            )
            .monospacedDigit()
        }

        static var iconHelperLabel: SwiftUI.Font {
            .system(
                size: LunaTokens.Typography.badge,
                weight: .regular
            )
        }

        static var monogramSerif: SwiftUI.Font {
            .system(
                size: 22.0,
                weight: .semibold,
                design: .serif
            )
        }

        static func searchHintUIFont() -> UIFont {
            UIFont.systemFont(ofSize: max(minimumPointSizeFloor, 22.0), weight: .regular)
        }

        static func subtitleSettingsPreviewPointSize(for preset: SubtitleFontSizePreset) -> CGFloat {
            switch preset {
            case .small: return 22.0
            case .normal: return 26.0
            case .large: return 30.0
            }
        }

        static func searchFieldUIFont(weight: UIFont.Weight = .medium) -> UIFont {
            UIFont.systemFont(ofSize: max(minimumPointSizeFloor, 30.0), weight: weight)
        }

        static func subtitleCueCTFont(
            descriptor: CTFontDescriptor,
            size pointSize: CGFloat,
            isBold: Bool,
            isItalic: Bool
        ) -> CTFont {
            let clampedSize = max(minimumPointSizeFloor, pointSize)
            var ctFont = CTFontCreateWithFontDescriptor(descriptor, clampedSize, nil)
            var desiredTraits: CTFontSymbolicTraits = []
            if isBold {
                desiredTraits.insert(.boldTrait)
            }
            if isItalic {
                desiredTraits.insert(.italicTrait)
            }
            if !desiredTraits.isEmpty,
               let styled = CTFontCreateCopyWithSymbolicTraits(
                   ctFont,
                   clampedSize,
                   nil,
                   desiredTraits,
                   desiredTraits
               ) {
                ctFont = styled
            }
            return ctFont
        }

        static func subtitleCueUIFont(
            descriptor: CTFontDescriptor? = nil,
            size pointSize: CGFloat,
            isBold: Bool = false,
            isItalic: Bool = false
        ) -> UIFont {
            let clampedSize = max(minimumPointSizeFloor, pointSize)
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
            .lineSpacing(LunaTheme.bodyLineSpacing)
            .foregroundStyle(LunaTheme.linenPrimary.opacity(opacity))
    }

    func lunaTechBadgeStyle() -> some View {
        self
            .font(LunaTheme.Font.badge)
            .tracking(LunaTheme.techBadgeTracking)
    }
}
