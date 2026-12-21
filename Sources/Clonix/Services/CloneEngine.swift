import Foundation
import AppKit

/// The core clone pipeline. Chooses a strategy based on the app:
///
/// - **Native (non-Electron):** copy the bundle → rewrite identity → recolor
///   icon → re-sign ad-hoc inside-out → register. Produces a fully independent
///   app with its own identity, settings, and Launchpad entry.
///
/// - **Electron/Chromium:** build a small *launcher* app plus a private copy of
///   the original, re-signed under its own bundle identifier, name and icon. The
///   launcher runs that copy with its own `--user-data-dir`. The separate
///   identity is what stops macOS treating clone and original as one app.
enum CloneEngine {
    enum CloneError: LocalizedError {
        case nameEmpty
        case destinationExists(String)
        case copyFailed(String)
        case plistRewriteFailed(String)
        case launcherFailed(String)
        case sourceExecutableMissing

        var errorDescription: String? {
            switch self {
            case .nameEmpty: return "Please enter a name for the clone."
            case .destinationExists(let p): return "A clone already exists at \(p). Choose a different name or location."
            case .copyFailed(let s): return "Failed to copy the app: \(s)"
            case .plistRewriteFailed(let s): return "Failed to update Info.plist: \(s)"
            case .launcherFailed(let s): return "Failed to build launcher: \(s)"
            case .sourceExecutableMissing: return "Could not find the original app's executable."
            }
        }
    }

    static func perform(source: InstalledApp,
                        config: CloneConfig,
                        log: (String) -> Void) throws -> CloneRecord {
        let fm = FileManager.default
        let name = config.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw CloneError.nameEmpty }

        try fm.createDirectory(at: config.destinationDirectory, withIntermediateDirectories: true)
        let destApp = config.destinationDirectory.appendingPathComponent("\(name).app")
        if fm.fileExists(atPath: destApp.path) {
            throw CloneError.destinationExists(destApp.path)
        }

        let bundleID = uniqueBundleID(base: config.proposedBundleID)

        if ElectronSupport.isElectron(source.bundleURL) {
            log("Electron/Chromium app detected — building an isolated launcher.")
            return try buildLauncherClone(source: source, config: config, destApp: destApp, bundleID: bundleID, name: name, log: log)
        } else {
            return try buildCopyClone(source: source, config: config, destApp: destApp, bundleID: bundleID, name: name, log: log)
        }
    }

    // MARK: - Native copy strategy

    private static func buildCopyClone(source: InstalledApp,
                                       config: CloneConfig,
                                       destApp: URL,
                                       bundleID: String,
                                       name: String,
                                       log: (String) -> Void) throws -> CloneRecord {
        let fm = FileManager.default
        log("Preparing clone “\(name)” (\(bundleID))")

        log("Copying app bundle…")
        let copy = Shell.run(Shell.ditto, [source.bundleURL.path, destApp.path])
        if !copy.ok { throw CloneError.copyFailed(copy.stderr) }

        log("Rewriting Info.plist (new identity)…")
        let executableName = readExecutableName(at: destApp)
        do {
            try rewriteInfoPlist(at: destApp, bundleID: bundleID, displayName: name, recoloredIcon: !config.iconStyle.isIdentity)
        } catch {
            try? fm.removeItem(at: destApp)
            throw CloneError.plistRewriteFailed(error.localizedDescription)
        }

        // Filter entitlements down to what an ad-hoc signature can actually carry,
        // and drop the original provisioning profile. Keeping team-bound
        // entitlements makes macOS refuse to launch the clone entirely.
        let entitlements = Signer.extractEntitlements(from: destApp, log: log)
        Signer.removeDeveloperArtifacts(from: destApp, log: log)

        if !config.iconStyle.isIdentity {
            log("Recoloring icon (\(config.tintMode.rawValue))…")
            recolorIcon(appForIconSource: source.bundleURL, into: destApp, config: config, log: log)
        }

        log("Removing quarantine attributes…")
        _ = Shell.run(Shell.xattr, ["-dr", "com.apple.quarantine", destApp.path])

        log("Re-signing (ad-hoc, inside-out)…")
        Signer.reSign(app: destApp, entitlements: entitlements, mainExecutableName: executableName, log: log)

        finishRegistration(destApp: destApp, config: config, log: log)

        return CloneRecord(displayName: name, bundleIdentifier: bundleID, clonePath: destApp.path,
                           sourceName: source.name, sourcePath: source.bundleURL.path,
                           createdAt: Date(), isLauncher: false,
                           tintModeRaw: config.tintMode.rawValue, tintRGB: tintComponents(config),
                           markStyleRaw: config.markStyle.rawValue, markRGB: markComponents(config),
                           metalRaw: config.metal.rawValue, markMetalRaw: config.markMetal.rawValue)
    }

    // MARK: - Electron launcher strategy

    private static func buildLauncherClone(source: InstalledApp,
                                           config: CloneConfig,
                                           destApp: URL,
                                           bundleID: String,
                                           name: String,
                                           log: (String) -> Void) throws -> CloneRecord {
        let fm = FileManager.default
        log("Preparing launcher “\(name)” (\(bundleID))")

        guard let originalExe = ElectronSupport.executablePath(of: source.bundleURL) else {
            throw CloneError.sourceExecutableMissing
        }

        let contents = destApp.appendingPathComponent("Contents")
        let macOS = contents.appendingPathComponent("MacOS")
        let resources = contents.appendingPathComponent("Resources")
        do {
            try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
            try fm.createDirectory(at: resources, withIntermediateDirectories: true)
        } catch { throw CloneError.launcherFailed(error.localizedDescription) }

        let dataDir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/\(name)", isDirectory: true)

        // Info.plist for our launcher bundle.
        let info: [String: Any] = [
            "CFBundleName": name,
            "CFBundleDisplayName": name,
            "CFBundleExecutable": "run",
            "CFBundleIdentifier": bundleID,
            "CFBundleIconFile": "AppIcon",
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": source.version ?? "1.0",
            "CFBundleInfoDictionaryVersion": "6.0",
            "LSMinimumSystemVersion": "13.0",
            "NSHighResolutionCapable": true,
        ]
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: contents.appendingPathComponent("Info.plist"))
        } catch {
            try? fm.removeItem(at: destApp)
            throw CloneError.launcherFailed("Info.plist: \(error.localizedDescription)")
        }

        // The clone runs a *private copy* of the original that carries its own
        // bundle identifier, name and icon.
        //
        // Two things were needed here. Running the original's binary directly
        // made the clone's process belong to the original's bundle. Copying it
        // to another path was still not enough, because macOS keys app identity
        // off CFBundleIdentifier: with the copy sharing the original's id, Launch
        // Services, the Dock and Cmd-Tab treated them as one app, so opening the
        // original activated the running clone and showed the clone's data.
        //
        // Re-signing the copy under a new identifier fixes it. Electron tolerates
        // that as long as the bundle layout is left alone — the earlier crashes
        // came from renaming the main executable, not from re-signing.
        //
        // The copy is made with APFS clone-on-write, so it is instant and costs
        // no extra disk, and it is refreshed whenever the original changes.
        let runtimeDir = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Clonix/Runtimes/\(bundleID)", isDirectory: true)
        let appName = source.bundleURL.lastPathComponent
        let runtimeID = "\(bundleID).rt"
        guard let runtimeExeName = readExecutableName(at: source.bundleURL) else {
            throw CloneError.sourceExecutableMissing
        }
        try? fm.createDirectory(at: runtimeDir, withIntermediateDirectories: true)

        // Entitlements the runtime copy is re-signed with: the original's, minus
        // anything an ad-hoc signature can't carry.
        let entFile = runtimeDir.appendingPathComponent("entitlements.plist")
        if let extracted = Signer.extractEntitlements(from: source.bundleURL, log: log) {
            try? fm.removeItem(at: entFile)
            try? fm.copyItem(at: extracted, to: entFile)
        } else {
            let fallback: [String: Any] = [
                "com.apple.security.cs.allow-jit": true,
                "com.apple.security.cs.allow-unsigned-executable-memory": true,
                "com.apple.security.cs.disable-library-validation": true,
            ]
            if let d = try? PropertyListSerialization.data(fromPropertyList: fallback, format: .xml, options: 0) {
                try? d.write(to: entFile)
            }
        }

        // Recolored icon for the runtime copy, so the running app shows the
        // clone's icon rather than the original's.
        let runtimeIcon = runtimeDir.appendingPathComponent("ClonixIcon.icns")
        try? fm.removeItem(at: runtimeIcon)
        if !config.iconStyle.isIdentity {
            let scratch = fm.temporaryDirectory.appendingPathComponent("clonix-rt-\(UUID().uuidString)", isDirectory: true)
            try? fm.createDirectory(at: scratch, withIntermediateDirectories: true)
            try? IconProcessor.writeICNS(for: source.bundleURL, style: config.iconStyle,
                                         destination: runtimeIcon, scratchDir: scratch)
            try? fm.removeItem(at: scratch)
        }

        // Build/refresh script. Kept on disk so the launcher and the background
        // updater can re-run it when the original updates.
        _ = originalExe  // the clone goes through the runtime copy instead
        SigningIdentity.ensure(log: log)
        let refresh = RuntimeScripts.refresh(orig: source.bundleURL.path, runtimeDir: runtimeDir,
                                             appName: appName, newID: runtimeID,
                                             name: name, dataDir: dataDir.path)
        let refreshURL = runtimeDir.appendingPathComponent("refresh.sh")
        try? refresh.write(to: refreshURL, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: refreshURL.path)

        log("Building private runtime copy with its own identity (\(runtimeID))…")
        let built = Shell.run("/bin/bash", [refreshURL.path])
        if !built.ok {
            log("⚠️ Runtime copy step reported a problem; see ~/Library/Logs/Clonix/sync.log")
        }

        log("Writing launcher (data profile: \(dataDir.lastPathComponent))…")
        let script = RuntimeScripts.launcher(orig: source.bundleURL.path, runtimeDir: runtimeDir,
                                             appName: appName, exe: runtimeExeName)
        let runURL = macOS.appendingPathComponent("run")
        do {
            try script.write(to: runURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: runURL.path)
        } catch {
            try? fm.removeItem(at: destApp)
            throw CloneError.launcherFailed("run script: \(error.localizedDescription)")
        }

        // Icon: the app's displayed icon, recolored if requested. Our launcher
        // uses CFBundleIconFile so the recolor is always honored.
        log(config.iconStyle.isIdentity ? "Copying icon…" : "Recoloring icon (\(config.tintMode.rawValue))…")
        let iconDest = resources.appendingPathComponent("AppIcon.icns")
        let scratch = fm.temporaryDirectory.appendingPathComponent("clonix-\(bundleID)", isDirectory: true)
        try? fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        do {
            try IconProcessor.writeICNS(for: source.bundleURL, style: config.iconStyle, destination: iconDest, scratchDir: scratch)
        } catch {
            log("⚠️ Icon step skipped: \(error.localizedDescription)")
        }
        try? fm.removeItem(at: scratch)

        log("Signing launcher (ad-hoc)…")
        _ = Shell.run(Shell.codesign, ["--force", "--sign", "-", destApp.path])

        finishRegistration(destApp: destApp, config: config, log: log)
        log("Note: while running, the window/Dock may show the original app’s name and icon; the separate account and data profile are fully independent.")

        return CloneRecord(displayName: name, bundleIdentifier: bundleID, clonePath: destApp.path,
                           sourceName: source.name, sourcePath: source.bundleURL.path,
                           createdAt: Date(), isLauncher: true, runtimePath: runtimeDir.path,
                           tintModeRaw: config.tintMode.rawValue, tintRGB: tintComponents(config),
                           markStyleRaw: config.markStyle.rawValue, markRGB: markComponents(config),
                           metalRaw: config.metal.rawValue, markMetalRaw: config.markMetal.rawValue)
    }

    // MARK: - Icon-only edits

    /// Change a launcher clone's icon without recreating it, even while it is
    /// open.
    ///
    /// - The launcher (what Finder, Launchpad and a pinned Dock icon show) is
    ///   updated immediately.
    /// - The private copy (what the running app's own Dock tile and app
    ///   switcher show) can't be touched while it runs, so its icon source is
    ///   replaced and its engine stamp cleared. It is rebuilt with the new icon
    ///   straight away if closed, otherwise by the background updater or the
    ///   launcher once it is quit.
    ///
    /// Returns true if the copy was rebuilt now, false if that waits for a quit.
    @discardableResult
    static func applyIcon(to record: CloneRecord, config: CloneConfig, log: (String) -> Void) -> Bool {
        let fm = FileManager.default
        let source = URL(fileURLWithPath: record.sourcePath)
        let style = config.iconStyle
        let scratch = fm.temporaryDirectory.appendingPathComponent("clonix-icon-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: scratch) }

        log(style.isIdentity ? "Restoring the original icon…" : "Applying the new icon…")
        let launcherIcon = record.cloneURL.appendingPathComponent("Contents/Resources/AppIcon.icns")
        do {
            try IconProcessor.writeICNS(for: source, style: style, destination: launcherIcon, scratchDir: scratch)
        } catch {
            log("⚠️ Icon step skipped: \(error.localizedDescription)")
        }
        _ = Shell.run(Shell.codesign, ["--force", "--sign", "-", record.cloneURL.path])
        _ = Shell.run(Shell.touch, [record.cloneURL.path])
        _ = Shell.run(Shell.lsregister, ["-f", record.cloneURL.path])
        NSWorkspace.shared.noteFileSystemChanged(record.cloneURL.path)

        guard let rt = record.runtimePath else { return true }
        let runtimeDir = URL(fileURLWithPath: rt, isDirectory: true)
        let runtimeIcon = runtimeDir.appendingPathComponent("ClonixIcon.icns")
        try? fm.removeItem(at: runtimeIcon)
        if !style.isIdentity {
            try? IconProcessor.writeICNS(for: source, style: style, destination: runtimeIcon, scratchDir: scratch)
        }
        // Stale stamp: whoever refreshes next rebuilds the copy with this icon.
        try? fm.removeItem(at: runtimeDir.appendingPathComponent(".engine"))

        if isRunning(runtimeDir: rt) {
            log("“\(record.displayName)” is open: its Dock tile switches to the new icon the next time you quit and reopen it.")
            return false
        }
        log("Updating the clone’s app copy…")
        _ = Shell.run("/bin/bash", [runtimeDir.appendingPathComponent("refresh.sh").path])
        return true
    }

    /// True if anything is running from the clone's runtime directory.
    static func isRunning(runtimeDir: String) -> Bool {
        Shell.run("/usr/bin/pgrep", ["-f", "^\(runtimeDir)/"]).ok
    }

    /// Record the icon settings on a clone record, so a later edit starts from them.
    static func stamp(_ config: CloneConfig, on record: inout CloneRecord) {
        record.tintModeRaw = config.tintMode.rawValue
        record.tintRGB = tintComponents(config)
        record.markStyleRaw = config.markStyle.rawValue
        record.markRGB = markComponents(config)
        record.metalRaw = config.metal.rawValue
        record.markMetalRaw = config.markMetal.rawValue
    }

    // MARK: - Migration

    /// Bring a launcher clone made by an older Clonix up to the current engine:
    /// regenerate its refresh.sh and launcher from the values baked into the
    /// old scripts. The copy itself is rebuilt later (by the background updater
    /// while the clone is closed, or the launcher on next open), because the
    /// engine stamp no longer matches. Returns true if anything changed.
    @discardableResult
    static func migrateLauncher(_ record: CloneRecord) -> Bool {
        let fm = FileManager.default
        guard let rt = record.runtimePath else { return false }
        let runtimeDir = URL(fileURLWithPath: rt, isDirectory: true)
        let refreshURL = runtimeDir.appendingPathComponent("refresh.sh")
        let run = record.cloneURL.appendingPathComponent("Contents/MacOS/run")
        guard let old = try? String(contentsOf: refreshURL, encoding: .utf8),
              let runText = try? String(contentsOf: run, encoding: .utf8) else { return false }
        if RuntimeScripts.isCurrent(old) && RuntimeScripts.isCurrent(runText) { return false }

        guard let orig = RuntimeScripts.value("STABLE", in: old) ?? RuntimeScripts.value("ORIG", in: old),
              let newID = RuntimeScripts.value("NEWID", in: old),
              let name = RuntimeScripts.value("NAME", in: old),
              let data = RuntimeScripts.value("DATA", in: old),
              let rtApp = RuntimeScripts.value("RTAPP", in: old) else { return false }
        let appName = URL(fileURLWithPath: rtApp).lastPathComponent
        guard let exe = readExecutableName(at: URL(fileURLWithPath: orig))
                ?? RuntimeScripts.value("BIN", in: runText).map({ URL(fileURLWithPath: $0).lastPathComponent })
        else { return false }

        let refresh = RuntimeScripts.refresh(orig: orig, runtimeDir: runtimeDir, appName: appName,
                                             newID: newID, name: name, dataDir: data)
        let launcher = RuntimeScripts.launcher(orig: orig, runtimeDir: runtimeDir, appName: appName, exe: exe)
        guard (try? refresh.write(to: refreshURL, atomically: true, encoding: .utf8)) != nil,
              (try? launcher.write(to: run, atomically: true, encoding: .utf8)) != nil else { return false }
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: refreshURL.path)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: run.path)
        _ = Shell.run(Shell.codesign, ["--force", "--sign", "-", record.cloneURL.path])
        return true
    }

    // MARK: - Shared steps

    private static func finishRegistration(destApp: URL, config: CloneConfig, log: (String) -> Void) {
        _ = Shell.run(Shell.xattr, ["-dr", "com.apple.quarantine", destApp.path])
        log("Registering with Launch Services…")
        _ = Shell.run(Shell.touch, [destApp.path])
        _ = Shell.run(Shell.lsregister, ["-f", destApp.path])

        if config.addToDock {
            log("Adding to Dock…")
            if let err = DockService.addToDock(destApp) { log("⚠️ \(err)") }
        }
        if config.launchAfterCreate {
            log("Launching clone…")
            _ = Shell.run(Shell.open, [destApp.path])
        }
        log("✅ Done — \(destApp.lastPathComponent)")
    }

    /// Recolor the source app's displayed icon into the copied clone, writing a
    /// fresh `.icns` and pointing the plist at it.
    private static func recolorIcon(appForIconSource: URL, into destApp: URL, config: CloneConfig, log: (String) -> Void) {
        let fm = FileManager.default
        let resources = destApp.appendingPathComponent("Contents/Resources")
        let iconDest = resources.appendingPathComponent("ClonixIcon.icns")
        let scratch = fm.temporaryDirectory.appendingPathComponent("clonix-icon-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: scratch, withIntermediateDirectories: true)
        do {
            try IconProcessor.writeICNS(for: appForIconSource, style: config.iconStyle, destination: iconDest, scratchDir: scratch)
        } catch {
            log("⚠️ Icon recolor skipped: \(error.localizedDescription)")
        }
        try? fm.removeItem(at: scratch)
    }

    // MARK: - Helpers

    /// sRGB components of the configured tint, so a rebuild can reproduce it.
    private static func tintComponents(_ config: CloneConfig) -> [Double]? {
        guard config.tintMode.usesColor,
              let c = NSColor(config.tintColor).usingColorSpace(.sRGB) else { return nil }
        return [Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)]
    }

    private static func markComponents(_ config: CloneConfig) -> [Double]? {
        guard config.markStyle == .color,
              let c = NSColor(config.markColor).usingColorSpace(.sRGB) else { return nil }
        return [Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)]
    }

    private static func readExecutableName(at appURL: URL) -> String? {
        let infoURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: infoURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return plist["CFBundleExecutable"] as? String
    }

    /// Rewrite identity keys. When `recoloredIcon` is true, point the icon at our
    /// generated `ClonixIcon.icns` and drop `CFBundleIconName` so the asset-catalog
    /// icon no longer wins over our recolored one.
    private static func rewriteInfoPlist(at appURL: URL, bundleID: String, displayName: String, recoloredIcon: Bool) throws {
        let infoURL = appURL.appendingPathComponent("Contents/Info.plist")
        let data = try Data(contentsOf: infoURL)
        var format = PropertyListSerialization.PropertyListFormat.xml
        guard var plist = try PropertyListSerialization.propertyList(
            from: data, options: .mutableContainersAndLeaves, format: &format
        ) as? [String: Any] else {
            throw CloneError.plistRewriteFailed("Info.plist is not a dictionary")
        }

        plist["CFBundleIdentifier"] = bundleID
        plist["CFBundleName"] = displayName
        plist["CFBundleDisplayName"] = displayName

        if recoloredIcon {
            plist["CFBundleIconFile"] = "ClonixIcon"
            plist.removeValue(forKey: "CFBundleIconName")
        }

        // Disable any embedded auto-updater (Sparkle). Left enabled, the clone
        // downloads the original developer's release and installs it over itself,
        // which replaces the clone's name, icon, and identity with the original
        // app's — silently undoing the clone. Updating is done by re-cloning.
        if plist["SUFeedURL"] != nil || plist["SUPublicEDKey"] != nil || plist["SUEnableAutomaticChecks"] != nil {
            plist["SUEnableAutomaticChecks"] = false
            plist["SUAutomaticallyUpdate"] = false
            plist["SUAllowsAutomaticUpdates"] = false
            plist.removeValue(forKey: "SUFeedURL")
        }

        let out = try PropertyListSerialization.data(fromPropertyList: plist, format: format, options: 0)
        try out.write(to: infoURL, options: .atomic)
    }

    private static func uniqueBundleID(base: String) -> String {
        let existing = Set(AppScanner.scan().map { $0.bundleIdentifier })
        if !existing.contains(base) { return base }
        var n = 2
        while existing.contains("\(base)-\(n)") { n += 1 }
        return "\(base)-\(n)"
    }
}
