import Foundation

/// Pins an app to the Dock by editing the Dock preferences plist.
enum DockService {
    /// Add the app at `appURL` to the persistent Dock and restart the Dock.
    /// Returns nil on success, or an error message.
    @discardableResult
    static func addToDock(_ appURL: URL) -> String? {
        // The Dock reads a `file-tile` dict from com.apple.dock persistent-apps.
        // We build the tile plist and append it via `defaults`.
        let tile = """
        <dict><key>tile-data</key><dict><key>file-data</key><dict>\
        <key>_CFURLString</key><string>\(appURL.path)</string>\
        <key>_CFURLStringType</key><integer>0</integer>\
        </dict></dict></dict>
        """

        let add = Shell.run(Shell.defaults, [
            "write", "com.apple.dock", "persistent-apps", "-array-add", tile
        ])
        if !add.ok {
            return "Failed to update Dock preferences: \(add.stderr)"
        }

        let restart = Shell.run(Shell.killall, ["Dock"])
        if !restart.ok {
            return "Added to Dock, but failed to restart the Dock: \(restart.stderr)"
        }
        return nil
    }
}
