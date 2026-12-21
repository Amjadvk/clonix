import Foundation
import SwiftUI

/// How the icon should be recolored.
enum TintMode: String, CaseIterable, Identifiable {
    case none = "Original"
    case hue = "Hue Shift"
    case monochrome = "Monochrome"
    case overlay = "Color Overlay"
    /// A metallic finish (gold, silver, bronze…) over the icon's coloured body.
    /// The raw value stays "Gold" because clone records store it; which metal
    /// is a separate setting.
    case metal = "Gold"

    var id: String { rawValue }

    /// Short label for the picker. The raw value is what clone records store,
    /// so it must not change.
    var title: String {
        switch self {
        case .none: return "Original"
        case .hue: return "Hue"
        case .monochrome: return "Mono"
        case .overlay: return "Overlay"
        case .metal: return "Metal"
        }
    }

    var usesColor: Bool { self == .hue || self == .monochrome || self == .overlay }
}

/// What happens to the icon's white/near-white artwork (e.g. Claude's
/// starburst). Hue-based tints can't touch it, since white has no hue, so it
/// is recoloured separately.
enum MarkStyle: String, CaseIterable, Identifiable {
    case keep = "Keep"
    case metal = "Gold"      // raw value kept for stored records
    case color = "Color"

    var id: String { rawValue }
    var title: String { self == .metal ? "Metal" : rawValue }
}

/// Metallic finishes. Each is a gradient from a dark edge tone, through the
/// body colour, to a pale specular band and back, laid diagonally.
enum Metal: String, CaseIterable, Identifiable {
    case gold = "Gold"
    case roseGold = "Rose Gold"
    case champagne = "Champagne"
    case silver = "Silver"
    case platinum = "Platinum"
    case gunmetal = "Gunmetal"
    case bronze = "Bronze"
    case copper = "Copper"

    var id: String { rawValue }

    /// Gradient stops (position, 0xRRGGBB).
    var stops: [(Double, UInt32)] {
        switch self {
        case .gold:      return [(0, 0x6B4310), (0.20, 0xA87420), (0.40, 0xE2B850), (0.52, 0xFBE7A1), (0.62, 0xEFCB6A), (0.80, 0xB98328), (1, 0x7A4C12)]
        case .roseGold:  return [(0, 0x6E3A2E), (0.20, 0xA8655A), (0.40, 0xD99A8A), (0.52, 0xF7D4C8), (0.62, 0xE3A897), (0.80, 0xB07062), (1, 0x734033)]
        case .champagne: return [(0, 0x7A6440), (0.20, 0xB09A6E), (0.40, 0xD9C79F), (0.52, 0xF6EBD0), (0.62, 0xE3D3AE), (0.80, 0xB8A177), (1, 0x80694A)]
        case .silver:    return [(0, 0x4A4F55), (0.20, 0x8A9097), (0.40, 0xC4C9CE), (0.52, 0xF4F6F8), (0.62, 0xD5D9DD), (0.80, 0x989EA5), (1, 0x555A60)]
        case .platinum:  return [(0, 0x6B7078), (0.20, 0xA9AEB5), (0.40, 0xDDE1E6), (0.52, 0xFFFFFF), (0.62, 0xE9ECEF), (0.80, 0xB3B8BF), (1, 0x737880)]
        case .gunmetal:  return [(0, 0x16181B), (0.20, 0x2C3035), (0.40, 0x4B5057), (0.52, 0x8A9098), (0.62, 0x5A5F66), (0.80, 0x33373C), (1, 0x1A1C1F)]
        case .bronze:    return [(0, 0x3E2510), (0.20, 0x704420), (0.40, 0xA8713A), (0.52, 0xD9A86C), (0.62, 0xB98448), (0.80, 0x7D4E24), (1, 0x45290F)]
        case .copper:    return [(0, 0x5A2510), (0.20, 0x9A4A25), (0.40, 0xD07A4A), (0.52, 0xF5B48A), (0.62, 0xDD8A5A), (0.80, 0xA8552C), (1, 0x5E2A12)]
        }
    }
}

/// User-chosen settings for a single clone operation.
struct CloneConfig {
    var displayName: String = ""
    var destinationDirectory: URL
    var tintMode: TintMode = .none
    var tintColor: Color = .blue
    var metal: Metal = .gold
    var markStyle: MarkStyle = .keep
    var markColor: Color = .white
    var markMetal: Metal = .gold
    var addToDock: Bool = false
    var launchAfterCreate: Bool = true

    /// A filesystem/bundle-id friendly slug derived from the display name.
    var slug: String {
        let allowed = CharacterSet.alphanumerics
        let lowered = displayName.lowercased()
        let mapped = lowered.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let collapsed = String(mapped)
            .split(separator: "-", omittingEmptySubsequences: true)
            .joined(separator: "-")
        return collapsed.isEmpty ? "clone" : collapsed
    }

    /// Proposed new bundle identifier (uniqueness is enforced by the engine).
    var proposedBundleID: String { "com.clonix.\(slug)" }

    static func defaultDestination() -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent("Applications/Clonix", isDirectory: true)
    }
}
