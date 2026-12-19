import SwiftUI
import UIKit
import XCTest
@testable import Luna

extension XCTestCase {
    func assertRGB(
        _ color: Color,
        r: Double,
        g: Double,
        b: Double,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        try assertUIRGB(UIColor(color), r: r, g: g, b: b, file: file, line: line)
    }

    func assertUIRGB(
        _ color: UIColor,
        r: Double,
        g: Double,
        b: Double,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark))
        var cr: CGFloat = 0
        var cg: CGFloat = 0
        var cb: CGFloat = 0
        var ca: CGFloat = 0
        XCTAssertTrue(resolved.getRed(&cr, green: &cg, blue: &cb, alpha: &ca), file: file, line: line)
        XCTAssertEqual(Double(cr), r / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(cg), g / 255.0, accuracy: 0.01, file: file, line: line)
        XCTAssertEqual(Double(cb), b / 255.0, accuracy: 0.01, file: file, line: line)
    }
}
