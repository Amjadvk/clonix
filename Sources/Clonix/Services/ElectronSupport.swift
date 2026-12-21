import Foundation

/// Detection for Electron/Chromium apps.
///
/// Electron/Chromium apps can be copied and re-signed, but only if the bundle
/// layout is left intact — renaming the main executable (as an in-bundle wrapper
/// would) is what makes Chromium abort at startup, not re-signing itself.
/// Clonix therefore keeps the copy untouched structurally, gives it its own
/// bundle identifier/name/icon, re-signs it ad-hoc, and drives it from a small
/// separate launcher app that supplies `--user-data-dir`.
enum ElectronSupport {
    /// True if the bundle ships the Electron Framework / Chromium helpers.
    static func isElectron(_ bundle: URL) -> Bool {
        let fw = bundle.appendingPathComponent("Contents/Frameworks/Electron Framework.framework")
        if FileManager.default.fileExists(atPath: fw.path) { return true }
        let frameworks = bundle.appendingPathComponent("Contents/Frameworks")
        if let items = try? FileManager.default.contentsOfDirectory(atPath: frameworks.path) {
            let hasHelper = items.contains { $0.contains("Helper") && $0.hasSuffix(".app") }
            let hasChromium = items.contains {
                $0.localizedCaseInsensitiveContains("electron") || $0.localizedCaseInsensitiveContains("chromium")
            }
            return hasHelper && hasChromium
        }
        return false
    }

    /// Absolute path to a bundle's main executable.
    static func executablePath(of bundle: URL) -> String? {
        let infoURL = bundle.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let exe = plist["CFBundleExecutable"] as? String
        else { return nil }
        return bundle.appendingPathComponent("Contents/MacOS/\(exe)").path
    }
}
