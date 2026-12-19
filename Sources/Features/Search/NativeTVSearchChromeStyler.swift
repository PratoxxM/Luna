import Foundation

#if os(tvOS)
import UIKit
import QuartzCore

/// Dedicated public-API UIKit/QuartzCore styler for `NativeTVSearchHost`:
/// curates the full-width tvOS search field to a calm Nordic Cinema Lounge bar (`#1D1611`),
/// tones down unfocused linear-keyboard special keys (`123`, `SPACE`, `⌫`) to warm `#261E17`,
/// and strips cold UIKit hairlines/backdrops under the keyboard without private APIs or layout loops.
@MainActor
enum NativeTVSearchChromeStyler {
    nonisolated static let searchFieldBaseUIColor = UIColor(
        red: 27.0 / 255.0,
        green: 21.0 / 255.0,
        blue: 16.0 / 255.0,
        alpha: 0.96
    )
    nonisolated static let searchFieldRestingRimUIColor = UIColor(
        red: 61.0 / 255.0,
        green: 46.0 / 255.0,
        blue: 32.0 / 255.0,
        alpha: 0.86
    )
    nonisolated static let searchFieldFocusedFillUIColor = UIColor(
        red: 39.0 / 255.0,
        green: 31.0 / 255.0,
        blue: 23.0 / 255.0,
        alpha: 0.98
    )
    nonisolated static let searchFieldFocusedRimTopUIColor = UIColor(
        red: 216.0 / 255.0,
        green: 186.0 / 255.0,
        blue: 132.0 / 255.0,
        alpha: 0.94
    )
    nonisolated static let searchFieldFocusedRimBottomUIColor = UIColor(
        red: 110.0 / 255.0,
        green: 85.0 / 255.0,
        blue: 54.0 / 255.0,
        alpha: 0.58
    )
    nonisolated static let specialKeyFillUIColor = UIColor(
        red: 38.0 / 255.0,
        green: 30.0 / 255.0,
        blue: 23.0 / 255.0,
        alpha: 1.0
    )
    nonisolated static let curatedMaxFieldWidth: CGFloat = 1140.0
    nonisolated static let curatedFieldCornerRadius: CGFloat = 16.0
    nonisolated static let focusedRimBorderWidth: CGFloat = 1.75
    nonisolated static let restingRimBorderWidth: CGFloat = 1.0
    nonisolated static let targetSearchIconPointSize: CGFloat = 25.0

    private static let specularRimLayerName = "luna.searchField.specularRim"
    private static let targetKeyplaneAlpha: CGFloat = 0.72

    nonisolated static func curatedHorizontalInset(forContainerWidth containerWidth: CGFloat) -> CGFloat {
        guard containerWidth > curatedMaxFieldWidth else { return 0 }
        return ((containerWidth - curatedMaxFieldWidth) * 0.5).rounded(.down)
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

    static func applySearchBarMarginsIfNeeded(to bar: UISearchBar) {
        let width = bar.bounds.width
        guard width > curatedMaxFieldWidth + 20 else { return }
        let sideInset = curatedHorizontalInset(forContainerWidth: width)
        if bar.preservesSuperviewLayoutMargins {
            bar.preservesSuperviewLayoutMargins = false
        }
        if bar.insetsLayoutMarginsFromSafeArea {
            bar.insetsLayoutMarginsFromSafeArea = false
        }
        let current = bar.directionalLayoutMargins
        if abs(current.leading - sideInset) > 1.0
            || abs(current.trailing - sideInset) > 1.0
            || abs(current.top) > 1.0
            || abs(current.bottom) > 1.0 {
            bar.directionalLayoutMargins = NSDirectionalEdgeInsets(
                top: 0,
                leading: sideInset,
                bottom: 0,
                trailing: sideInset
            )
        }
    }

    static func styleSearchTextFields(
        in view: UIView,
        placeholderText: String,
        isHeaderFocused: Bool = false,
        depth: Int = 0
    ) {
        guard depth < 6 else { return }
        for subview in view.subviews {
            if let textField = subview as? UITextField {
                applySearchFieldStyling(
                    to: textField,
                    placeholderText: placeholderText,
                    isHeaderFocused: isHeaderFocused
                )
            }
            styleSearchTextFields(
                in: subview,
                placeholderText: placeholderText,
                isHeaderFocused: isHeaderFocused,
                depth: depth + 1
            )
        }
    }

    static func applySearchFieldStyling(
        to textField: UITextField,
        placeholderText: String,
        isHeaderFocused: Bool = false
    ) {
        let isFieldFocused = isHeaderFocused || textField.isFocused || textField.isFirstResponder
        let targetFont = LunaTheme.Font.searchFieldUIFont(weight: .medium)
        let targetPlaceholderFont = LunaTheme.Font.searchFieldUIFont(weight: .regular)
        let targetBackground = isFieldFocused ? searchFieldFocusedFillUIColor : searchFieldBaseUIColor
        let targetTextColor = UIColor(LunaTheme.linenPrimary)
        let targetTintColor = UIColor(LunaTheme.champagneLight)

        if textField.overrideUserInterfaceStyle != .dark {
            textField.overrideUserInterfaceStyle = .dark
        }
        if textField.keyboardAppearance != .dark {
            textField.keyboardAppearance = .dark
        }
        if textField.borderStyle != .none {
            textField.borderStyle = .none
        }
        if textField.font != targetFont {
            textField.font = targetFont
        }
        if textField.backgroundColor != targetBackground {
            textField.backgroundColor = targetBackground
        }
        if abs(textField.layer.cornerRadius - curatedFieldCornerRadius) > 0.1 {
            textField.layer.cornerRadius = curatedFieldCornerRadius
        }
        if textField.layer.cornerCurve != .continuous {
            textField.layer.cornerCurve = .continuous
        }
        if !textField.layer.masksToBounds {
            textField.layer.masksToBounds = true
        }
        if textField.layer.borderWidth != 0 {
            textField.layer.borderWidth = 0
        }
        if textField.layer.borderColor != nil {
            textField.layer.borderColor = nil
        }
        if textField.textColor != targetTextColor {
            textField.textColor = targetTextColor
        }
        if textField.tintColor != targetTintColor {
            textField.tintColor = targetTintColor
        }

        let existingPlaceholder = textField.attributedPlaceholder
        let existingFont: UIFont? = (existingPlaceholder?.length ?? 0) > 0
            ? existingPlaceholder?.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
            : nil
        if existingPlaceholder?.string != placeholderText || existingFont != targetPlaceholderFont {
            textField.attributedPlaceholder = NSAttributedString(
                string: placeholderText,
                attributes: [
                    .foregroundColor: UIColor(LunaTheme.sandMuted.opacity(0.68)),
                    .font: targetPlaceholderFont,
                ]
            )
        }

        if let leftView = textField.leftView {
            styleSearchLeadingIcon(in: leftView, isFocused: isFieldFocused)
        }

        stripTextFieldColdMaterial(in: textField)
        updateSearchFieldRimLayer(on: textField, isFocused: isFieldFocused)
        NativeTVSearchDictationHintLayer.update(on: textField, isFieldFocused: isFieldFocused)
    }

    static func styleSearchLeadingIcon(in leftView: UIView, isFocused: Bool, depth: Int = 0) {
        guard depth <= 3 else { return }
        let iconTint = isFocused ? searchFieldFocusedRimTopUIColor : UIColor(LunaTheme.sandMuted.opacity(0.72))
        if leftView.tintColor != iconTint {
            leftView.tintColor = iconTint
        }
        if let imageView = leftView as? UIImageView {
            if imageView.tintColor != iconTint {
                imageView.tintColor = iconTint
            }
            let targetConfig = UIImage.SymbolConfiguration(
                pointSize: targetSearchIconPointSize,
                weight: .medium,
                scale: .medium
            )
            if let img = imageView.image, img.isSymbolImage {
                if imageView.preferredSymbolConfiguration != targetConfig {
                    imageView.preferredSymbolConfiguration = targetConfig
                }
                if imageView.contentMode != .center {
                    imageView.contentMode = .center
                }
                if max(img.size.width, img.size.height) > 34.0,
                   let resized = UIImage(systemName: "magnifyingglass", withConfiguration: targetConfig)?
                       .withRenderingMode(.alwaysTemplate) {
                    imageView.image = resized
                }
                if max(imageView.image?.size.width ?? 0, imageView.image?.size.height ?? 0) <= 34.0,
                   imageView.contentMode == .center,
                   !CATransform3DIsIdentity(imageView.layer.transform) {
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    imageView.layer.transform = CATransform3DIdentity
                    CATransaction.commit()
                }
            } else {
                let measured = max(
                    imageView.image?.size.width ?? 0,
                    imageView.image?.size.height ?? 0,
                    imageView.bounds.width,
                    imageView.bounds.height
                )
                if measured > 34.0 {
                    let scale = min(1.0, max(0.42, targetSearchIconPointSize / measured))
                    if abs(imageView.layer.transform.m11 - scale) > 0.01 {
                        CATransaction.begin()
                        CATransaction.setDisableActions(true)
                        imageView.layer.transform = CATransform3DMakeScale(scale, scale, 1.0)
                        CATransaction.commit()
                    }
                }
            }
            return
        }
        for child in leftView.subviews {
            styleSearchLeadingIcon(in: child, isFocused: isFocused, depth: depth + 1)
        }
    }

    private static func updateSearchFieldRimLayer(on textField: UITextField, isFocused: Bool) {
        let bounds = textField.bounds
        guard bounds.width > 10, bounds.height > 10 else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let rimWidth: CGFloat = isFocused ? focusedRimBorderWidth : restingRimBorderWidth
        let targetLocationCount = isFocused ? 3 : 2

        let rimLayer: CAGradientLayer
        let didCreateRim: Bool
        if let existing = textField.layer.sublayers?.first(where: { $0.name == specularRimLayerName }) as? CAGradientLayer {
            rimLayer = existing
            didCreateRim = false
        } else {
            let layer = CAGradientLayer()
            layer.name = specularRimLayerName
            layer.zPosition = 50
            layer.startPoint = CGPoint(x: 0.5, y: 0.0)
            layer.endPoint = CGPoint(x: 0.5, y: 1.0)
            textField.layer.addSublayer(layer)
            rimLayer = layer
            didCreateRim = true
        }

        let didChangeBounds = rimLayer.frame != bounds
        let didChangeFocus = rimLayer.locations?.count != targetLocationCount
        if didCreateRim || didChangeBounds {
            rimLayer.frame = bounds
        }
        if didCreateRim || didChangeFocus {
            rimLayer.colors = isFocused
                ? [
                    searchFieldFocusedRimTopUIColor.cgColor,
                    UIColor(red: 159.0 / 255.0, green: 126.0 / 255.0, blue: 82.0 / 255.0, alpha: 0.72).cgColor,
                    searchFieldFocusedRimBottomUIColor.cgColor,
                ]
                : [
                    searchFieldRestingRimUIColor.withAlphaComponent(0.92).cgColor,
                    searchFieldRestingRimUIColor.withAlphaComponent(0.62).cgColor,
                ]
            rimLayer.locations = isFocused ? [0.0, 0.52, 1.0] : [0.0, 1.0]
        }

        let maskLayer: CAShapeLayer
        if let existingMask = rimLayer.mask as? CAShapeLayer {
            maskLayer = existingMask
        } else {
            let shape = CAShapeLayer()
            shape.fillColor = UIColor.clear.cgColor
            shape.strokeColor = UIColor.white.cgColor
            rimLayer.mask = shape
            maskLayer = shape
        }

        if didCreateRim || didChangeBounds || abs(maskLayer.lineWidth - rimWidth) > 0.05 || maskLayer.path == nil {
            let inset = rimWidth * 0.5
            maskLayer.frame = bounds
            maskLayer.lineWidth = rimWidth
            maskLayer.path = UIBezierPath(
                roundedRect: bounds.insetBy(dx: inset, dy: inset),
                cornerRadius: max(0, curatedFieldCornerRadius - inset)
            ).cgPath
        }
    }

    static func stripTextFieldColdMaterial(in textField: UITextField) {
        for child in textField.subviews {
            let className = String(describing: type(of: child))
            if let visualEffect = child as? UIVisualEffectView {
                if visualEffect.effect != nil {
                    visualEffect.effect = nil
                }
                if visualEffect.backgroundColor != .clear {
                    visualEffect.backgroundColor = .clear
                }
                if visualEffect.contentView.backgroundColor != .clear {
                    visualEffect.contentView.backgroundColor = .clear
                }
                if !visualEffect.isHidden {
                    visualEffect.isHidden = true
                }
            } else if className.contains("Background") {
                if child.backgroundColor != .clear {
                    child.backgroundColor = .clear
                }
                if !child.isHidden {
                    child.isHidden = true
                }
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
