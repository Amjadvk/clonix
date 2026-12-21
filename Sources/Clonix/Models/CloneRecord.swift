import Foundation

/// A persisted record of a clone that Clonix created.
struct CloneRecord: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var displayName: String
    var bundleIdentifier: String
    var clonePath: String          // Path to the created .app
    var sourceName: String         // Original app's name
    var sourcePath: String         // Original app's bundle path
    var createdAt: Date
    /// True when this clone is a launcher that runs the original app with a
    /// separate data profile (used for Electron/Chromium apps). Optional so old
    /// records without the field still decode.
    var isLauncher: Bool? = false
    /// For launcher clones: the private runtime copy of the original app that
    /// the launcher executes. Needed so the clone is its own macOS app instance
    /// rather than a second window of the original. Removed when the clone is
    /// deleted. Optional so old records still decode.
    var runtimePath: String? = nil
    /// Icon tint used when the clone was created, so Rebuild can reproduce it.
    /// Optional so records written before this existed still decode.
    var tintModeRaw: String? = nil
    var tintRGB: [Double]? = nil
    /// How the icon's white artwork was recoloured, for the same reason.
    var markStyleRaw: String? = nil
    var markRGB: [Double]? = nil
    /// Which metal, for the Metal style and for metal white parts.
    var metalRaw: String? = nil
    var markMetalRaw: String? = nil

    var cloneURL: URL { URL(fileURLWithPath: clonePath) }

    /// The app-support data directory macOS will use for this clone.
    var dataDirectoryURL: URL {
        FileManager.default
            .homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/\(displayName)", isDirectory: true)
    }

    var stillExists: Bool {
        FileManager.default.fileExists(atPath: clonePath)
    }
}
