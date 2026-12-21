import Foundation
import SwiftUI
import AppKit

/// Where the single compact window currently is. The app is a small stepper:
/// clones list → pick app → configure → back to the list.
enum Route: Equatable {
    case clones
    case pickApp
    case configure
    case about
}

@MainActor
final class CloneViewModel: ObservableObject {
    @Published var route: Route = .clones

    // Discovered apps
    @Published var installedApps: [InstalledApp] = []
    @Published var isScanning = false
    @Published var searchText = ""

    // Selection + derived compatibility
    @Published var selectedApp: InstalledApp? { didSet { onAppSelected() } }
    @Published var compatibility: Compatibility?

    // Configuration for the current clone
    @Published var config: CloneConfig = CloneConfig(destinationDirectory: CloneConfig.defaultDestination())
    @Published var useCustomDirectory = false

    /// Non-nil while the configure step is editing an existing clone rather than
    /// creating a new one.
    @Published var rebuildTarget: CloneRecord?
    /// The clone being edited is open: only its icon can change right now.
    @Published var editingWhileRunning = false

    // Run state
    @Published var isCloning = false
    @Published var logLines: [String] = []
    @Published var showLog = false
    @Published var lastError: String?
    @Published var finished = false

    let store = CloneStore()

    var filteredApps: [InstalledApp] {
        guard !searchText.isEmpty else { return installedApps }
        return installedApps.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    var isEditing: Bool { rebuildTarget != nil }

    // MARK: - Navigation

    func startNewClone() {
        rebuildTarget = nil
        selectedApp = nil
        searchText = ""
        config = CloneConfig(destinationDirectory: CloneConfig.defaultDestination())
        useCustomDirectory = false
        route = .pickApp
        if installedApps.isEmpty { refresh() }
    }

    func choose(_ app: InstalledApp) {
        selectedApp = app
        route = .configure
    }

    func back() {
        switch route {
        case .configure:
            route = isEditing ? .clones : .pickApp
            if isEditing { rebuildTarget = nil; editingWhileRunning = false }
        case .pickApp, .about: route = .clones
        case .clones: break
        }
    }

    // MARK: - Scanning

    func refresh() {
        // Clones made by older versions used a date-based update check that can
        // miss updates; upgrade their launchers in place.
        for r in store.records where r.isLauncher == true && r.stillExists {
            syncLauncherVersion(r)
        }
        installUpdater(kick: true, migrate: true)
        isScanning = true
        Task.detached(priority: .userInitiated) {
            let apps = AppScanner.scan()
            await MainActor.run {
                self.installedApps = apps
                self.isScanning = false
            }
        }
    }

    private func onAppSelected() {
        guard let app = selectedApp else { compatibility = nil; return }
        if !isEditing { config.displayName = "\(app.name) Clone" }
        finished = false
        lastError = nil
        let bundle = app.bundleURL
        Task.detached(priority: .userInitiated) {
            let compat = CompatibilityChecker.check(InstalledApp(
                name: app.name, bundleURL: bundle,
                bundleIdentifier: app.bundleIdentifier,
                version: app.version, executableName: app.executableName))
            await MainActor.run { self.compatibility = compat }
        }
    }

    // MARK: - Pickers

    func chooseCustomDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        panel.message = "Choose where to create the clone"
        if panel.runModal() == .OK, let url = panel.url {
            config.destinationDirectory = url
            useCustomDirectory = true
        }
    }

    func chooseSourceApp() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Select"
        if panel.runModal() == .OK, let url = panel.url, let app = AppScanner.loadApp(at: url) {
            if !installedApps.contains(where: { $0.id == app.id }) { installedApps.insert(app, at: 0) }
            choose(app)
        }
    }

    // MARK: - Save (create or rebuild)

    func save() {
        guard let app = selectedApp else { return }
        if !useCustomDirectory && !isEditing {
            config.destinationDirectory = CloneConfig.defaultDestination()
        }

        let target = rebuildTarget
        let cfg = config

        // Same name and place: only the look changed, so update the icon in
        // place instead of recreating the clone. Works while it is open.
        if let target, target.isLauncher == true, !needsRebuild(target),
           cfg.displayName == target.displayName,
           cfg.destinationDirectory.standardizedFileURL.path
               == target.cloneURL.deletingLastPathComponent().standardizedFileURL.path {
            saveIconOnly(target, cfg)
            return
        }
        if editingWhileRunning {
            logLines = ["⚠️ “\(target?.displayName ?? "This clone")” is open.",
                        "Quit it to change its name or location. Icon changes can be saved while it’s open."]
            lastError = "Clone is open"
            finished = false
            showLog = true
            return
        }

        logLines = []
        lastError = nil
        finished = false
        isCloning = true
        showLog = true

        Task.detached(priority: .userInitiated) {
            // The data profile lives at ~/Library/Application Support/<name>, so
            // renaming a clone would otherwise point it at a brand new, empty
            // profile and look like a fresh install. Carry the existing profile
            // across to the new name first.
            if let target, target.displayName != cfg.displayName {
                let fm = FileManager.default
                let oldData = target.dataDirectoryURL
                let newData = fm.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Application Support/\(cfg.displayName)",
                                            isDirectory: true)
                if fm.fileExists(atPath: oldData.path) {
                    // Only move into an unused slot; never overwrite real data.
                    let newIsEmpty = (try? fm.contentsOfDirectory(atPath: newData.path))?.isEmpty ?? true
                    if !fm.fileExists(atPath: newData.path) {
                        try? fm.moveItem(at: oldData, to: newData)
                        Task { @MainActor in
                            self.logLines.append("Moved existing data to “\(cfg.displayName)”.")
                        }
                    } else if newIsEmpty {
                        try? fm.removeItem(at: newData)
                        try? fm.moveItem(at: oldData, to: newData)
                        Task { @MainActor in
                            self.logLines.append("Moved existing data to “\(cfg.displayName)”.")
                        }
                    } else {
                        Task { @MainActor in
                            self.logLines.append("⚠️ “\(cfg.displayName)” already has its own data; the old profile was left at “\(target.displayName)”.")
                        }
                    }
                }
            }

            // Rebuilding replaces the old bundle and runtime.
            if let target {
                try? FileManager.default.removeItem(at: target.cloneURL)
                if let rt = target.runtimePath {
                    try? FileManager.default.removeItem(at: URL(fileURLWithPath: rt))
                }
            }
            do {
                let record = try CloneEngine.perform(source: app, config: cfg) { line in
                    Task { @MainActor in self.logLines.append(line) }
                }
                await MainActor.run {
                    if let target { self.store.remove(target) }
                    self.store.add(record)
                    self.installUpdater()
                    self.isCloning = false
                    self.finished = true
                }
            } catch {
                await MainActor.run {
                    self.logLines.append("❌ \(error.localizedDescription)")
                    self.lastError = error.localizedDescription
                    self.isCloning = false
                }
            }
        }
    }

    private func saveIconOnly(_ target: CloneRecord, _ cfg: CloneConfig) {
        logLines = []
        lastError = nil
        finished = false
        isCloning = true
        showLog = true
        Task.detached(priority: .userInitiated) {
            CloneEngine.applyIcon(to: target, config: cfg) { line in
                Task { @MainActor in self.logLines.append(line) }
            }
            var stamped = target
            CloneEngine.stamp(cfg, on: &stamped)
            let updated = stamped
            await MainActor.run {
                self.store.update(updated)
                self.logLines.append("✅ Saved.")
                self.isCloning = false
                self.finished = true
            }
        }
    }

    /// Called when the progress sheet is dismissed after a successful run.
    func finishAndReturnToList() {
        showLog = false
        rebuildTarget = nil
        editingWhileRunning = false
        selectedApp = nil
        route = .clones
    }

    // MARK: - Clone actions

    func launch(_ record: CloneRecord) { _ = Shell.run(Shell.open, [record.clonePath]) }

    func reveal(_ record: CloneRecord) {
        NSWorkspace.shared.activateFileViewerSelecting([record.cloneURL])
    }

    /// True when a clone predates the current engine and should be rebuilt.
    func needsRebuild(_ record: CloneRecord) -> Bool {
        guard record.isLauncher == true, record.stillExists else { return false }
        guard record.runtimePath != nil, let app = runtimeApp(record) else { return true }
        guard let d = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let dict = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
              let id = dict["CFBundleIdentifier"] as? String, id.hasSuffix(".rt"),
              let exe = dict["CFBundleExecutable"] as? String
        else { return true }
        // Current runtimes bake the data directory in via a wrapper next to the binary.
        return !FileManager.default.fileExists(
            atPath: app.appendingPathComponent("Contents/MacOS/\(exe).bin").path)
    }

    /// Open the configure step pre-filled, so a rebuild keeps (and can adjust)
    /// the name, icon colour and location.
    func beginRebuild(_ record: CloneRecord) {
        let running = record.runtimePath.map { CloneEngine.isRunning(runtimeDir: $0) } ?? false
        // An open launcher clone can still have its icon edited; anything that
        // needs a full rebuild has to wait until it is quit.
        let iconEditable = record.isLauncher == true && !needsRebuild(record)
        if running && !iconEditable {
            logLines = ["⚠️ “\(record.displayName)” is still running.",
                        "Quit it first, then rebuild — otherwise macOS keeps showing the old instance."]
            lastError = "Clone is still running"
            finished = false
            showLog = true
            return
        }
        guard let source = AppScanner.loadApp(at: URL(fileURLWithPath: record.sourcePath)) else {
            logLines = ["❌ The original app is no longer at \(record.sourcePath)."]
            lastError = "Original app missing"
            showLog = true
            return
        }

        rebuildTarget = record
        editingWhileRunning = running
        var cfg = CloneConfig(destinationDirectory: record.cloneURL.deletingLastPathComponent())
        cfg.displayName = record.displayName
        cfg.launchAfterCreate = false
        if let raw = record.tintModeRaw, let mode = TintMode(rawValue: raw) { cfg.tintMode = mode }
        if let rgb = record.tintRGB, rgb.count == 3 {
            cfg.tintColor = Color(red: rgb[0], green: rgb[1], blue: rgb[2])
        }
        if let raw = record.markStyleRaw, let mark = MarkStyle(rawValue: raw) { cfg.markStyle = mark }
        if let raw = record.metalRaw, let m = Metal(rawValue: raw) { cfg.metal = m }
        if let raw = record.markMetalRaw, let m = Metal(rawValue: raw) { cfg.markMetal = m }
        if let rgb = record.markRGB, rgb.count == 3 {
            cfg.markColor = Color(red: rgb[0], green: rgb[1], blue: rgb[2])
        }
        config = cfg
        useCustomDirectory = true          // keep it exactly where it already lives
        selectedApp = source
        route = .configure
    }

    // MARK: - Keeping clones in step with the original

    private func bundleVersion(_ app: URL) -> String? {
        guard let d = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let p = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any]
        else { return nil }
        return p["CFBundleVersion"] as? String
    }

    /// The clone's private copy: in App.noindex (current layout) or directly in
    /// the runtime directory (older clones, until they are rebuilt).
    private func runtimeApp(_ record: CloneRecord) -> URL? {
        guard let rt = record.runtimePath else { return nil }
        let fm = FileManager.default
        for dir in [URL(fileURLWithPath: rt).appendingPathComponent("App.noindex"), URL(fileURLWithPath: rt)] {
            if let items = try? fm.contentsOfDirectory(atPath: dir.path),
               let app = items.first(where: { $0.hasSuffix(".app") }) {
                return dir.appendingPathComponent(app)
            }
        }
        return nil
    }

    /// The version the clone is actually running vs. the original's.
    func versions(_ record: CloneRecord) -> (clone: String?, original: String?) {
        (runtimeApp(record).flatMap(bundleVersion),
         bundleVersion(URL(fileURLWithPath: record.sourcePath)))
    }

    /// Keep the version shown in Finder's Get Info for the launcher in step with
    /// the version the clone actually runs. It used to be frozen at creation,
    /// which made an out-of-date clone look current (or vice versa).
    func syncLauncherVersion(_ record: CloneRecord) {
        guard record.isLauncher == true,
              let rt = runtimeApp(record),
              let d = try? Data(contentsOf: rt.appendingPathComponent("Contents/Info.plist")),
              let rp = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any],
              let running = rp["CFBundleShortVersionString"] as? String else { return }
        let plistURL = record.cloneURL.appendingPathComponent("Contents/Info.plist")
        guard let ld = try? Data(contentsOf: plistURL),
              var lp = try? PropertyListSerialization.propertyList(from: ld, format: nil) as? [String: Any],
              (lp["CFBundleShortVersionString"] as? String) != running else { return }
        lp["CFBundleShortVersionString"] = running
        guard let out = try? PropertyListSerialization.data(fromPropertyList: lp, format: .xml, options: 0),
              (try? out.write(to: plistURL, options: .atomic)) != nil else { return }
        _ = Shell.run(Shell.codesign, ["--force", "--sign", "-", record.cloneURL.path])
    }

    /// True when the original app has been updated but this clone is still on
    /// the previous version (typically because it stayed open across the update).
    func updateAvailable(_ record: CloneRecord) -> Bool {
        guard record.isLauncher == true, record.stillExists, !needsRebuild(record) else { return false }
        let v = versions(record)
        guard let c = v.clone, let o = v.original else { return false }
        return c != o
    }

    /// Bring a clone up to the original's version. If it is open, it is asked to
    /// quit normally first (so it can save), then reopened afterwards.
    func updateClone(_ record: CloneRecord) {
        guard let rt = record.runtimePath else { return }
        let refresh = URL(fileURLWithPath: rt).appendingPathComponent("refresh.sh").path
        let runtimeID = "\(record.bundleIdentifier).rt"
        let v = versions(record)

        logLines = ["Updating “\(record.displayName)” from \(v.clone ?? "?") to \(v.original ?? "?")…"]
        lastError = nil
        finished = false
        isCloning = true
        showLog = true

        Task.detached(priority: .userInitiated) {
            let running = { Shell.run("/usr/bin/pgrep", ["-f", "\(rt)/"]).ok }
            let wasRunning = running()
            if wasRunning {
                await MainActor.run { self.logLines.append("Quitting the running clone…") }
                _ = Shell.run("/usr/bin/osascript", ["-e", "tell application id \"\(runtimeID)\" to quit"])
                for _ in 0..<40 where running() { try? await Task.sleep(nanoseconds: 500_000_000) }
                if running() {
                    await MainActor.run {
                        self.logLines.append("⚠️ It didn’t quit (an unsaved prompt may be open). Quit it, then try again.")
                        self.lastError = "Clone still running"
                        self.isCloning = false
                    }
                    return
                }
            }

            await MainActor.run { self.logLines.append("Rebuilding the clone’s private copy…") }
            let result = Shell.run("/bin/bash", [refresh])
            let after = await MainActor.run { self.versions(record) }

            if wasRunning { _ = Shell.run(Shell.open, [record.clonePath]) }

            await MainActor.run {
                self.syncLauncherVersion(record)
                if after.clone == after.original {
                    self.logLines.append("✅ Now on \(after.clone ?? "?")" + (wasRunning ? " — reopened." : "."))
                    self.finished = true
                } else {
                    self.logLines.append("❌ Update failed: \(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
                    self.lastError = "Update failed"
                }
                self.isCloning = false
                self.objectWillChange.send()
            }
        }
    }

    func delete(_ record: CloneRecord, removeData: Bool) {
        try? FileManager.default.removeItem(at: record.cloneURL)
        if let runtime = record.runtimePath {
            try? FileManager.default.removeItem(at: URL(fileURLWithPath: runtime))
        }
        if removeData, FileManager.default.fileExists(atPath: record.dataDirectoryURL.path) {
            try? FileManager.default.removeItem(at: record.dataDirectoryURL)
        }
        store.remove(record)
        installUpdater()
    }

    /// Keep the background updater matched to the current set of clones.
    private func installUpdater(kick: Bool = false, migrate: Bool = false) {
        let records = store.records
        Task.detached(priority: .utility) {
            // The signing identity must exist before any clone is (re)built.
            SigningIdentity.ensure()
            if migrate {
                for r in records where r.isLauncher == true && r.stillExists {
                    CloneEngine.migrateLauncher(r)
                }
            }
            AutoUpdater.sync(records: records)
            if kick { AutoUpdater.kick() }
        }
    }
}
