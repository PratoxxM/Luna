import Foundation

#if os(tvOS)
import UIKit
import QuartzCore

/// Dedicated public-API UIKit/QuartzCore styler for `NativeTVSearchHost`:
/// curates the full-width tvOS search field to a calm Nordic Cinema Lounge bar (`#1D1611`),
/// tones down unfocused linear-keyboard special keys (`123`, `SPACE`, `⌫`) to warm `#261E17`,
/// and strips cold UIKit hairlines/backdrops under the keyboard without private APIs.
@MainActor
enum NativeTVSearchChromeStyler {
    nonisolated static let searchFieldBaseUIColor = UIColor(
        red: 29.0 / 255.0,
        green: 22.0 / 255.0,
        blue: 17.0 / 255.0,
        alpha: 0.96
    )
    nonisolated static let specialKeyFillUIColor = UIColor(
        red: 38.0 / 255.0,
        green: 30.0 / 255.0,
        blue: 23.0 / 255.0,
        alpha: 1.0
    )
    nonisolated static let curatedMaxFieldWidth: CGFloat = 1140.0
    nonisolated static let curatedFieldHeight: CGFloat = 64.0
    nonisolated static let curatedFieldCornerRadius: CGFloat = 16.0

    private static let leadingIconIdentifier = "luna.search.leadingIcon"
    private static let focusedFillLayerName = "luna.searchField.focusedFill"
    private static let specularRimLayerName = "luna.searchField.specularRim"

    nonisolated static func curatedSearchFieldFrame(currentFrame: CGRect, superviewWidth: CGFloat) -> CGRect {
        let targetWidth = superviewWidth > 0 ? min(superviewWidth, curatedMaxFieldWidth) : currentFrame.width
        let targetX = superviewWidth > 0 ? (superviewWidth - targetWidth) * 0.5 : currentFrame.origin.x
        let targetHeight = min(max(currentFrame.height, 58.0), curatedFieldHeight)
        let targetY = currentFrame.midY - targetHeight * 0.5
        return CGRect(x: targetX, y: targetY, width: targetWidth, height: targetHeight)
    }

    nonisolated static func isSpecialKeyboardKeyLabel(_ raw: String?) -> Bool {
        guard let raw else { return false }
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tokens: Set<String> = [
            "123", "abc", "#+=", "space", "mellomrom",
            "slett", "delete", "backspace", "⌫",
            "tøm", "clear", "tidligere", "recent",
            "more", "numbers", "globe", "dictation", "shift",
        ]
        return tokens.contains(normalized)
    }

    static func styleSearchTextFields(in view: UIView, placeholderText: String, depth: Int = 0) {
        guard depth < 6 else { return }
        for subview in view.subviews {
            if let textField = subview as? UITextField {
                applySearchFieldStyling(to: textField, placeholderText: placeholderText)
            }
            styleSearchTextFields(in: subview, placeholderText: placeholderText, depth: depth + 1)
        }
    }

    static func applySearchFieldStyling(to textField: UITextField, placeholderText: String) {
        let isFieldFocused = textField.isFocused || textField.isFirstResponder
        textField.overrideUserInterfaceStyle = .dark
        textField.keyboardAppearance = .dark
        textField.borderStyle = .none
        textField.font = LunaTheme.Font.searchFieldUIFont(weight: .medium)
        textField.backgroundColor = isFieldFocused ? .clear : searchFieldBaseUIColor
        textField.layer.cornerRadius = curatedFieldCornerRadius
        textField.layer.cornerCurve = .continuous
        textField.layer.masksToBounds = true
        textField.layer.borderWidth = 0
        textField.layer.borderColor = nil
        textField.textColor = UIColor(LunaTheme.linenPrimary)
        textField.tintColor = UIColor(LunaTheme.champagneLight)
        textField.attributedPlaceholder = NSAttributedString(
            string: placeholderText,
            attributes: [
                .foregroundColor: UIColor(LunaTheme.sandMuted.opacity(0.68)),
                .font: LunaTheme.Font.searchFieldUIFont(weight: .regular),
            ]
        )

        if let superview = textField.superview,
           (superview.bounds.width > curatedMaxFieldWidth + 40 || textField.frame.height > curatedFieldHeight + 4) {
            let curated = curatedSearchFieldFrame(currentFrame: textField.frame, superviewWidth: superview.bounds.width)
            if abs(textField.frame.width - curated.width) > 2
                || abs(textField.frame.height - curated.height) > 2
                || abs(textField.frame.origin.x - curated.origin.x) > 2 {
                textField.frame = curated
            }
        }

        installLeadingIconIfNeeded(on: textField, isFocused: isFieldFocused)
        stripTextFieldColdMaterial(in: textField)
        updateSearchFieldLayers(on: textField, isFocused: isFieldFocused)
    }

    private static func installLeadingIconIfNeeded(on textField: UITextField, isFocused: Bool) {
        let iconTint = UIColor(isFocused ? LunaTheme.specularRimTop : LunaTheme.sandMuted.opacity(0.72))
        if let existing = textField.leftView, existing.accessibilityIdentifier == leadingIconIdentifier {
            existing.subviews.compactMap { $0 as? UIImageView }.forEach { $0.tintColor = iconTint }
            textField.leftViewMode = .always
            return
        }
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 60, height: 36))
        container.accessibilityIdentifier = leadingIconIdentifier
        container.isUserInteractionEnabled = false
        let config = UIImage.SymbolConfiguration(pointSize: 24, weight: .medium)
        let imageView = UIImageView(image: UIImage(systemName: "magnifyingglass", withConfiguration: config))
        imageView.tintColor = iconTint
        imageView.contentMode = .scaleAspectFit
        imageView.frame = CGRect(x: 22, y: 6, width: 24, height: 24)
        container.addSubview(imageView)
        textField.leftView = container
        textField.leftViewMode = .always
    }

    private static func updateSearchFieldLayers(on textField: UITextField, isFocused: Bool) {
        let bounds = textField.bounds
        guard bounds.width > 10, bounds.height > 10 else { return }

        if isFocused {
            let fillLayer = (textField.layer.sublayers?.first { $0.name == focusedFillLayerName } as? CAGradientLayer)
                ?? {
                    let layer = CAGradientLayer()
                    layer.name = focusedFillLayerName
                    layer.startPoint = CGPoint(x: 0.5, y: 0.0)
                    layer.endPoint = CGPoint(x: 0.5, y: 1.0)
                    textField.layer.insertSublayer(layer, at: 0)
                    return layer
                }()
            fillLayer.frame = bounds
            fillLayer.cornerRadius = curatedFieldCornerRadius
            fillLayer.cornerCurve = .continuous
            fillLayer.colors = [
                UIColor(LunaTheme.modalRowFocusedTop).cgColor,
                UIColor(LunaTheme.controlFocusedBottom).cgColor,
            ]
            fillLayer.isHidden = false
        } else {
            textField.layer.sublayers?.first { $0.name == focusedFillLayerName }?.isHidden = true
        }

        let rimWidth: CGFloat = isFocused ? LunaTheme.controlFocusedBorderWidth : 0.9
        let rimLayer = (textField.layer.sublayers?.first { $0.name == specularRimLayerName } as? CAGradientLayer)
            ?? {
                let layer = CAGradientLayer()
                layer.name = specularRimLayerName
                layer.startPoint = CGPoint(x: 0.5, y: 0.0)
                layer.endPoint = CGPoint(x: 0.5, y: 1.0)
                textField.layer.addSublayer(layer)
                return layer
            }()
        rimLayer.frame = bounds
        rimLayer.colors = isFocused
            ? [
                UIColor(LunaTheme.specularRimTop.opacity(0.78)).cgColor,
                UIColor(LunaTheme.specularRimMid.opacity(0.38)).cgColor,
                UIColor(LunaTheme.specularRimBottom.opacity(0.22)).cgColor,
            ]
            : [
                UIColor(LunaTheme.warmSpecular.opacity(0.13)).cgColor,
                UIColor(LunaTheme.warmSpecular.opacity(0.03)).cgColor,
            ]
        rimLayer.locations = isFocused ? [0.0, 0.48, 1.0] : [0.0, 1.0]

        let maskLayer = (rimLayer.mask as? CAShapeLayer) ?? {
            let shape = CAShapeLayer()
            shape.fillColor = UIColor.clear.cgColor
            shape.strokeColor = UIColor.white.cgColor
            rimLayer.mask = shape
            return shape
        }()
        let inset = rimWidth * 0.5
        maskLayer.frame = bounds
        maskLayer.lineWidth = rimWidth
        maskLayer.path = UIBezierPath(
            roundedRect: bounds.insetBy(dx: inset, dy: inset),
            cornerRadius: max(0, curatedFieldCornerRadius - inset)
        ).cgPath
    }

    static func stripTextFieldColdMaterial(in textField: UITextField) {
        for child in textField.subviews {
            let className = String(describing: type(of: child))
            if let visualEffect = child as? UIVisualEffectView {
                visualEffect.effect = nil
                visualEffect.backgroundColor = .clear
                visualEffect.contentView.backgroundColor = .clear
                visualEffect.isHidden = true
            } else if className.contains("Background") {
                child.backgroundColor = .clear
                child.isHidden = true
            }
        }
    }

    static func styleSearchKeyboardSpecialKeys(
        in target: UIView,
        excluding resultsView: UIView,
        sentinel: UIView,
        visited: inout Set<ObjectIdentifier>,
        styledKeyCount: inout Int
    ) {
        guard visited.insert(ObjectIdentifier(target)).inserted else { return }
        if target === resultsView || target === sentinel || target is UITextField { return }

        let isCandidateKey = (target is UIButton) || (target is UIControl) || (target is UICollectionViewCell)
        let width = max(target.bounds.width, target.frame.width)
        let height = max(target.bounds.height, target.frame.height)
        let matchesKeySize = (32...360).contains(width) && (24...96).contains(height)

        if (isCandidateKey || matchesKeySize), width > 0, height > 0 {
            var labels: [UILabel] = []
            var images: [UIImageView] = []
            var effects: [UIVisualEffectView] = []
            collectKeyChromeSubviews(in: target, labels: &labels, images: &images, effects: &effects)

            let button = target as? UIButton
            let hasSpecialText = labels.contains { isSpecialKeyboardKeyLabel($0.text) }
                || isSpecialKeyboardKeyLabel(button?.currentTitle)
                || isSpecialKeyboardKeyLabel(button?.configuration?.title)
                || isSpecialKeyboardKeyLabel(target.accessibilityLabel)
                || isSpecialKeyboardKeyLabel(target.accessibilityIdentifier)
            let hasSymbolWithoutChar = isCandidateKey
                && images.contains { $0.image != nil }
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
        excluding resultsView: UIView,
        sentinel: UIView,
        styledKeyCount: Int,
        visited: inout Set<ObjectIdentifier>
    ) {
        guard styledKeyCount == 0 else { return }
        guard visited.insert(ObjectIdentifier(target)).inserted else { return }
        if target === resultsView || target === sentinel || target is UITextField { return }

        let className = String(describing: type(of: target))
        let width = max(target.bounds.width, target.frame.width)
        let height = max(target.bounds.height, target.frame.height)
        if className.contains("Keyplane"), width > 600, height > 20, height < 140 {
            target.tintColor = UIColor(LunaTheme.sandMuted)
            target.alpha = 0.68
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
            hostSurface.backgroundColor = nil
            hostSurface.layer.borderWidth = 0
            hostSurface.layer.borderColor = nil
            effects.forEach {
                $0.isHidden = false
                $0.contentView.backgroundColor = nil
            }
            return
        }

        if let button = target as? UIButton, var config = button.configuration {
            config.baseBackgroundColor = specialKeyFillUIColor
            config.baseForegroundColor = sandColor
            button.configuration = config
        }

        effects.forEach { effect in
            let hasTextOrIcon = labels.contains { $0.isDescendant(of: effect) }
                || images.contains { $0.isDescendant(of: effect) }
            effect.effect = nil
            if hasTextOrIcon {
                effect.isHidden = false
                effect.contentView.backgroundColor = specialKeyFillUIColor
            } else {
                effect.isHidden = true
            }
        }
        hostSurface.backgroundColor = specialKeyFillUIColor
        hostSurface.layer.cornerRadius = min(height * 0.5, 10)
        hostSurface.layer.cornerCurve = .continuous
        hostSurface.layer.masksToBounds = true
        hostSurface.layer.borderWidth = 0.8
        hostSurface.layer.borderColor = UIColor(LunaTheme.warmSpecular.opacity(0.08)).cgColor

        labels.forEach { $0.textColor = sandColor }
        (target as? UIButton)?.setTitleColor(sandColor, for: .normal)
        images.forEach { imageView in
            if let img = imageView.image, img.renderingMode != .alwaysTemplate {
                imageView.image = img.withRenderingMode(.alwaysTemplate)
            }
            imageView.tintColor = sandColor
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

    static func stripChromeRecursively(
        in target: UIView,
        containerView: UIView,
        excluding resultsView: UIView,
        sentinel: UIView,
        containerWidth: CGFloat,
        visited: inout Set<ObjectIdentifier>
    ) {
        guard visited.insert(ObjectIdentifier(target)).inserted else { return }
        if target === resultsView || target === sentinel { return }
        if target is UITextField || target is UICollectionViewCell { return }

        stripThinDividerSublayers(
            in: target.layer,
            excludingLayer: resultsView.layer,
            containerWidth: containerWidth,
            depth: 0
        )

        if target !== containerView {
            let className = String(describing: type(of: target))
            let width = max(target.bounds.width, target.frame.width)
            let boundsHeight = target.bounds.height
            let frameHeight = target.frame.height

            if width >= containerWidth * 0.5, target.layer.borderWidth > 0 {
                target.layer.borderWidth = 0
                target.layer.borderColor = nil
            }

            if ((boundsHeight > 0 && boundsHeight <= 6.0) || (frameHeight > 0 && frameHeight <= 6.0))
                && width >= 160
                && !isDescendantOfTextFieldOrCell(target) {
                target.isHidden = true
                target.alpha = 0
                target.layer.opacity = 0
                target.backgroundColor = .clear
                return
            }

            if let imageView = target as? UIImageView,
               let image = imageView.image,
               image.size.height > 0,
               image.size.height <= 4.0,
               width >= 160,
               !isDescendantOfTextFieldOrCell(imageView) {
                imageView.isHidden = true
                imageView.alpha = 0
                imageView.layer.opacity = 0
                return
            }

            if className.contains("UISearchBarBackground")
                || className.contains("Separator")
                || className.contains("Hairline")
                || className.contains("Divider")
                || className.contains("BarBackground")
                || className.contains("Rule")
                || className.contains("LineView") {
                target.isHidden = true
                target.alpha = 0
                target.layer.opacity = 0
                return
            }

            if let visualEffect = target as? UIVisualEffectView {
                if !isDescendantOfTextFieldOrCell(visualEffect),
                   width >= containerWidth * 0.65 || boundsHeight >= 120 || className.contains("Backdrop") {
                    visualEffect.effect = nil
                    visualEffect.backgroundColor = .clear
                    visualEffect.contentView.backgroundColor = .clear
                    visualEffect.isHidden = true
                    return
                }
            } else if !(target is UIScrollView), width >= containerWidth * 0.75, boundsHeight >= 90 {
                target.backgroundColor = .clear
            }
        }

        for subview in target.subviews {
            stripChromeRecursively(
                in: subview,
                containerView: containerView,
                excluding: resultsView,
                sentinel: sentinel,
                containerWidth: containerWidth,
                visited: &visited
            )
        }
    }

    private static func stripThinDividerSublayers(
        in layer: CALayer,
        excludingLayer: CALayer,
        containerWidth: CGFloat,
        depth: Int
    ) {
        guard depth < 4, let sublayers = layer.sublayers else { return }
        for sublayer in sublayers {
            if sublayer === excludingLayer || sublayer.delegate is UIView { continue }
            let width = max(sublayer.bounds.width, sublayer.frame.width)
            let boundsHeight = sublayer.bounds.height
            let frameHeight = sublayer.frame.height
            if width >= containerWidth * 0.5, sublayer.borderWidth > 0 {
                sublayer.borderWidth = 0
                sublayer.borderColor = nil
            }
            let isThinLayer = ((boundsHeight > 0 && boundsHeight <= 6.0) || (frameHeight > 0 && frameHeight <= 6.0))
                && width >= 160
            let isThinShapePath: Bool = {
                guard let shape = sublayer as? CAShapeLayer, let path = shape.path else { return false }
                let bbox = path.boundingBoxOfPath
                return !bbox.isNull && bbox.width >= 160 && bbox.height <= 6.0
            }()
            let layerName = (sublayer.name ?? "").lowercased()
            let hasDividerName = layerName.contains("separator")
                || layerName.contains("hairline")
                || layerName.contains("divider")
                || layerName.contains("rule")
            if isThinLayer || isThinShapePath || hasDividerName {
                sublayer.isHidden = true
                sublayer.opacity = 0
                sublayer.backgroundColor = nil
                continue
            }
            stripThinDividerSublayers(
                in: sublayer,
                excludingLayer: excludingLayer,
                containerWidth: containerWidth,
                depth: depth + 1
            )
        }
    }

    private static func isDescendantOfTextFieldOrCell(_ candidate: UIView) -> Bool {
        var current: UIView? = candidate
        while let node = current {
            if node is UITextField || node is UICollectionViewCell { return true }
            current = node.superview
        }
        return false
    }
}
#endif
