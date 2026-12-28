import SwiftUI

/// Status colors that stay legible as small text. The system green, orange and red
/// fall below a 4.5:1 contrast ratio on light surfaces, so light appearances use
/// darker shades. Dark appearances need only a lighter red.
public enum FritzStatusColor {
    public static let success = adaptive(light: NSColor(srgbRed: 0.05, green: 0.45, blue: 0.18, alpha: 1), dark: .systemGreen)
    public static let warning = adaptive(light: NSColor(srgbRed: 0.64, green: 0.32, blue: 0.00, alpha: 1), dark: .systemOrange)
    public static let failure = adaptive(light: NSColor(srgbRed: 0.78, green: 0.11, blue: 0.09, alpha: 1),
                                         dark: NSColor(srgbRed: 1.00, green: 0.42, blue: 0.39, alpha: 1))

    private static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
}
