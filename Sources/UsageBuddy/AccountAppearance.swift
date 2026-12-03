import AppKit
import SwiftUI

extension AccountColor {
    var nsColor: NSColor {
        switch self {
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .teal: .systemTeal
        case .green: .systemGreen
        case .orange: .systemOrange
        case .red: .systemRed
        case .pink: .systemPink
        case .graphite: .secondaryLabelColor
        }
    }
    var swiftUIColor: Color { Color(nsColor: nsColor) }
    func symbolImage(_ symbol: String) -> NSImage? {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(paletteColors: [nsColor]))
        image?.isTemplate = false
        return image
    }
}
