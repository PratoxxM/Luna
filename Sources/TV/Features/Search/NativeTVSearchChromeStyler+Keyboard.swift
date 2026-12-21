#if os(tvOS)
import UIKit

extension NativeTVSearchChromeStyler {
    static func styleSearchKeyboardSpecialKeys(
        in target: UIView,
        excluding resultsView: UIView? = nil,
        sentinel: UIView,
        visited: inout Set<ObjectIdentifier>,
        styledKeyCount: inout Int
    ) {
        guard visited.insert(ObjectIdentifier(target)).inserted else { return }
        if let resultsView, target === resultsView { return }
        if target === sentinel || target is UITextField { return }

        let isCandidateKey = (target is UIButton) || (target is UICollectionViewCell)
        let width = max(target.bounds.width, target.frame.width)
        let height = max(target.bounds.height, target.frame.height)
        let matchesKeySize = (32...360).contains(width) && (24...96).contains(height)

        if isCandidateKey && matchesKeySize {
            var labels: [UILabel] = []
            var images: [UIImageView] = []
            var effects: [UIVisualEffectView] = []
            collectKeyChromeSubviews(in: target, labels: &labels, images: &images, effects: &effects)

            let button = target as? UIButton
            let hasSpecialText = labels.contains { isSpecialKeyboardKeyLabel($0.text) }
                || isSpecialKeyboardKeyLabel(button?.currentTitle)
                || isSpecialKeyboardKeyLabel(target.accessibilityLabel)
                || isSpecialKeyboardKeyLabel(target.accessibilityIdentifier)
            let hasSymbolWithoutChar = images.contains { $0.image != nil }
                && labels.allSatisfy { ($0.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).count != 1 }

            if hasSpecialText || hasSymbolWithoutChar {
                styledKeyCount += 1
                applySpecialKeySurface(
                    target: target,
                    height: height,
                    labels: labels,
                    images: images,
                    effects: effects
                )
                return
            }
        }

        for subview in target.subviews {
            styleSearchKeyboardSpecialKeys(
                in: subview,
                excluding: resultsView,
                sentinel: sentinel,
                visited: &visited,
                styledKeyCount: &styledKeyCount
            )
        }
    }

    static func applyKeyplaneFallbackIfNeeded(
        in target: UIView,
        excluding resultsView: UIView? = nil,
        sentinel: UIView,
        styledKeyCount: Int,
        visited: inout Set<ObjectIdentifier>
    ) {
        guard styledKeyCount == 0 else { return }
        guard visited.insert(ObjectIdentifier(target)).inserted else { return }
        if let resultsView, target === resultsView { return }
        if target === sentinel || target is UITextField { return }

        let className = String(describing: type(of: target))
        let width = max(target.bounds.width, target.frame.width)
        let height = max(target.bounds.height, target.frame.height)
        if className.contains("Keyplane"), width > 600, height > 20, height < 140 {
            let sandTint = UIColor(LunaTheme.sandMuted)
            if target.tintColor != sandTint {
                target.tintColor = sandTint
            }
            if abs(target.alpha - targetKeyplaneAlpha) > 0.01 {
                target.alpha = targetKeyplaneAlpha
            }
            return
        }
        for subview in target.subviews {
            applyKeyplaneFallbackIfNeeded(
                in: subview,
                excluding: resultsView,
                sentinel: sentinel,
                styledKeyCount: styledKeyCount,
                visited: &visited
            )
        }
    }

    private static func applySpecialKeySurface(
        target: UIView,
        height: CGFloat,
        labels: [UILabel],
        images: [UIImageView],
        effects: [UIVisualEffectView]
    ) {
        let hostSurface = (target as? UICollectionViewCell)?.contentView ?? target
        let sandColor = UIColor(LunaTheme.sandMuted)

        if target.isFocused {
            if hostSurface.backgroundColor != nil {
                hostSurface.backgroundColor = nil
            }
            if hostSurface.layer.borderWidth != 0 {
                hostSurface.layer.borderWidth = 0
            }
            if hostSurface.layer.borderColor != nil {
                hostSurface.layer.borderColor = nil
            }
            effects.forEach {
                if $0.isHidden { $0.isHidden = false }
                if $0.contentView.backgroundColor != nil { $0.contentView.backgroundColor = nil }
            }
            return
        }

        effects.forEach { effect in
            let hasTextOrIcon = labels.contains { $0.isDescendant(of: effect) }
                || images.contains { $0.isDescendant(of: effect) }
            if hasTextOrIcon {
                if effect.isHidden { effect.isHidden = false }
                if effect.contentView.backgroundColor != specialKeyFillUIColor {
                    effect.contentView.backgroundColor = specialKeyFillUIColor
                }
            } else if !effect.isHidden {
                effect.isHidden = true
            }
        }

        let targetRadius = min(height * 0.5, 10)
        if hostSurface.backgroundColor != specialKeyFillUIColor {
            hostSurface.backgroundColor = specialKeyFillUIColor
        }
        if abs(hostSurface.layer.cornerRadius - targetRadius) > 0.1 {
            hostSurface.layer.cornerRadius = targetRadius
        }
        if hostSurface.layer.cornerCurve != .continuous {
            hostSurface.layer.cornerCurve = .continuous
        }
        if !hostSurface.layer.masksToBounds {
            hostSurface.layer.masksToBounds = true
        }
        if abs(hostSurface.layer.borderWidth - 0.8) > 0.05 {
            hostSurface.layer.borderWidth = 0.8
        }
        let targetBorderColor = UIColor(LunaTheme.warmSpecular.opacity(0.08)).cgColor
        if hostSurface.layer.borderColor != targetBorderColor {
            hostSurface.layer.borderColor = targetBorderColor
        }

        labels.forEach {
            if $0.textColor != sandColor { $0.textColor = sandColor }
        }
        if let button = target as? UIButton, button.titleColor(for: .normal) != sandColor {
            button.setTitleColor(sandColor, for: .normal)
        }
        images.forEach {
            if $0.tintColor != sandColor { $0.tintColor = sandColor }
        }
    }

    private static func collectKeyChromeSubviews(
        in root: UIView,
        labels: inout [UILabel],
        images: inout [UIImageView],
        effects: inout [UIVisualEffectView]
    ) {
        for child in root.subviews {
            if let label = child as? UILabel { labels.append(label) }
            else if let image = child as? UIImageView { images.append(image) }
            else if let effect = child as? UIVisualEffectView { effects.append(effect) }
            collectKeyChromeSubviews(in: child, labels: &labels, images: &images, effects: &effects)
        }
    }
}
#endif
