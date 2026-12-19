import LunaEngineCore
import SwiftUI
import UIKit

public extension LunaSubtitleLuminanceSpec {
    var fillColor: Color {
        Color(red: textFill.r, green: textFill.g, blue: textFill.b, opacity: 1.0)
    }

    var fillUIColor: UIColor {
        UIColor(red: textFill.r, green: textFill.g, blue: textFill.b, alpha: 1.0)
    }

    var bitmapMultiplyColor: Color {
        Color(red: bitmapMultiply.r, green: bitmapMultiply.g, blue: bitmapMultiply.b, opacity: 1.0)
    }

    func richTextUIColor(for source: LunaSubtitleColor?) -> UIColor {
        let resolved = richTextColor(for: source)
        return UIColor(red: resolved.r, green: resolved.g, blue: resolved.b, alpha: 1.0)
    }
}
