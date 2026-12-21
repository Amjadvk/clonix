import Foundation
import AppKit

/// Discovers installed applications on disk.
enum AppScanner {
    /// Directories scanned for `.app` bundles.
    static var searchDirectories: [URL] {
        let fm = FileManager.default
        var dirs: [URL] = [URL(fileURLWithPath: "/Applications")]
        let userApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        dirs.append(userApps)
        dirs.append(URL(fileURLWithPath: "/Applications/Utilities"))
        return dirs
    }

    /// Scan for installed apps (non-recursive except explicit sub-dirs above).
    static func scan() -> [InstalledApp] {
        let fm = FileManager.default
        var seen = Set<String>()
        var results: [InstalledApp] = []

        for dir in searchDirectories {
            guard let entries = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { continue }

            for url in entries where url.pathExtension == "app" {
                let path = url.standardizedFileURL.path
                if seen.contains(path) { continue }
                if let app = loadApp(at: url) {
                    seen.insert(path)
                    results.append(app)
                }
            }
        }

        return results.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Read metadata for a single .app bundle.
    static func loadApp(at url: URL) -> InstalledApp? {
        let infoURL = url.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }

        let bundleID = plist["CFBundleIdentifier"] as? String ?? ""
        // Skip helper/agent-only bundles with no identifier.
        guard !bundleID.isEmpty else { return nil }

        let display = (plist["CFBundleDisplayName"] as? String)
            ?? (plist["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent

        let workspace = NSWorkspace.shared
        let icon = workspace.icon(forFile: url.path)
        icon.size = NSSize(width: 64, height: 64)

        return InstalledApp(
            name: display,
            bundleURL: url,
            bundleIdentifier: bundleID,
            version: plist["CFBundleShortVersionString"] as? String,
            executableName: plist["CFBundleExecutable"] as? String,
            icon: icon
        )
    }
}
