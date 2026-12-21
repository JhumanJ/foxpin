import AppKit
import FoxpinCore
import SwiftUI

enum Brand {
    static let ink = color(0x361B11)
    static let accent = color(0xFF541C)
    static let apricot = color(0xFFAD70)
    static let paper = color(0xFFF2E4)
    static let rust = color(0xA92408)

    static func color(_ rgb: Int) -> NSColor {
        NSColor(
            srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
    static func adaptive(_ name: String, _ light: NSColor, _ dark: NSColor) -> Color {
        Color(
            nsColor: NSColor(name: NSColor.Name("Foxpin" + name)) { appearance in
                appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            })
    }

    private static func image(_ asset: String) -> NSImage? {
        NSImage(contentsOf: Resources.directory.appendingPathComponent("Brand/" + asset))
    }
    @MainActor static let menu: NSImage = {
        let icon = image("menu@2x.png") ?? NSApp.applicationIconImage!
        icon.size = NSSize(width: 18, height: 18)
        icon.isTemplate = true
        icon.accessibilityDescription = "Foxpin"
        return icon
    }()
    @MainActor static let symbol: NSImage = image("symbole.svg") ?? NSApp.applicationIconImage
}

extension Color {
    static let ink = Color(nsColor: Brand.ink)
    static let mandarine = Color(nsColor: Brand.accent)
    static let apricot = Color(nsColor: Brand.apricot)
    static let paper = Color(nsColor: Brand.paper)
    // Darker orange preserves contrast for small type on light backgrounds.
    static let rust = Brand.adaptive("Tint", Brand.rust, Brand.apricot)
    static let surface = Brand.adaptive("Canvas", Brand.color(0xF9F9F8), Brand.color(0x1B1B1D))
    static let sectionFill = Brand.adaptive("Section", .white, Brand.color(0x262628))
    static let elevated = Brand.adaptive("Selected", .white, Brand.color(0x424245))
    static let controlFill = Brand.adaptive("Secondary", Brand.color(0xEFEFED), Brand.color(0x343436))
    static let muted = Brand.adaptive("Muted", Brand.color(0x656567), Brand.color(0xB9B8BB))
    static let success = Brand.adaptive("Success", Brand.color(0x187246), Brand.color(0x7FDEAD))
    static let actionFill = Brand.adaptive("Action", Brand.color(0xCF390A), Brand.apricot)
    static let actionText = Brand.adaptive("ActionText", .white, Brand.ink)
    static let line = Color.primary.opacity(0.065)
}
