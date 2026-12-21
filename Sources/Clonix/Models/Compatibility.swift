import Foundation

/// Result of inspecting an app for how well it will clone.
struct Compatibility: Hashable {
    enum Level: Int, Comparable {
        case green = 0   // Clones cleanly (non-sandboxed, esp. Electron)
        case yellow = 1  // Clones but may lose entitlement-bound features
        case red = 2     // Should not be cloned (MAS / sandboxed / Apple system)

        static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let level: Level
    /// Human-readable reasons contributing to the rating.
    let reasons: [String]
    /// True when cloning is outright blocked.
    var isBlocked: Bool { level == .red }

    var symbol: String {
        switch level {
        case .green: return "🟢"
        case .yellow: return "🟡"
        case .red: return "🔴"
        }
    }

    var headline: String {
        switch level {
        case .green: return "Clones cleanly"
        case .yellow: return "Clones with caveats"
        case .red: return "Not clonable"
        }
    }
}
