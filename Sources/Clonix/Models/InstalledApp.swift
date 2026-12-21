import Foundation
import AppKit

/// A macOS application discovered on disk that can be cloned.
struct InstalledApp: Identifiable, Hashable {
    var id: String { bundleURL.path }

    let name: String                 // Display name (CFBundleDisplayName / CFBundleName / file name)
    let bundleURL: URL               // Path to the .app bundle
    let bundleIdentifier: String     // CFBundleIdentifier
    let version: String?             // CFBundleShortVersionString
    let executableName: String?      // CFBundleExecutable

    /// Cached icon, loaded lazily by the scanner.
    var icon: NSImage?

    var infoPlistURL: URL {
        bundleURL.appendingPathComponent("Contents/Info.plist")
    }
}
