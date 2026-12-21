import SwiftUI
import Sparkle

/// Entry point. Supports a hidden `--headless-clone <sourceApp> <name>` mode used
/// for testing the clone engine without the GUI; otherwise launches the app.
@main
struct Entry {
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--headless-clone"), args.count > i + 2 {
            runHeadlessClone(sourcePath: args[i + 1], name: args[i + 2])
            return
        }
        // Testing: --headless-icon <launcher.app> <source.app> [--tint metal] [--metal Silver]
        if let i = args.firstIndex(of: "--headless-icon"), args.count > i + 2 {
            let launcher = URL(fileURLWithPath: args[i + 1])
            let bundleID = Bundle(url: launcher)?.bundleIdentifier ?? ""
            let rt = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/Clonix/Runtimes/\(bundleID)").path
            let record = CloneRecord(displayName: launcher.deletingPathExtension().lastPathComponent,
                                     bundleIdentifier: bundleID, clonePath: launcher.path,
                                     sourceName: "", sourcePath: args[i + 2], createdAt: Date(),
                                     isLauncher: true, runtimePath: rt)
            var config = CloneConfig(destinationDirectory: launcher.deletingLastPathComponent())
            if let t = args.firstIndex(of: "--tint"), args.count > t + 1,
               let mode = TintMode.allCases.first(where: { $0.title.lowercased() == args[t + 1].lowercased() }) {
                config.tintMode = mode
            }
            if let m = args.firstIndex(of: "--metal"), args.count > m + 1, let metal = Metal(rawValue: args[m + 1]) {
                config.metal = metal
            }
            let rebuilt = CloneEngine.applyIcon(to: record, config: config) { print("  \($0)") }
            print("REBUILT_NOW=\(rebuilt)")
            exit(0)
        }
        ClonixApp.main()
    }

    static func runHeadlessClone(sourcePath: String, name: String) {
        let url = URL(fileURLWithPath: sourcePath)
        guard let app = AppScanner.loadApp(at: url) else {
            print("ERROR: could not read app at \(sourcePath)"); exit(1)
        }
        var config = CloneConfig(destinationDirectory: CloneConfig.defaultDestination())
        config.displayName = name
        config.launchAfterCreate = false
        config.addToDock = false
        // Optional tint testing: --tint <mode> --color <r,g,b 0-1>
        let a = CommandLine.arguments
        if let ti = a.firstIndex(of: "--tint"), a.count > ti + 1,
           let mode = TintMode.allCases.first(where: { $0.rawValue.lowercased() == a[ti+1].lowercased() }) {
            config.tintMode = mode
        }
        if let ci = a.firstIndex(of: "--color"), a.count > ci + 1 {
            let p = a[ci+1].split(separator: ",").compactMap { Double($0) }
            if p.count == 3 { config.tintColor = Color(red: p[0], green: p[1], blue: p[2]) }
        }
        do {
            let record = try CloneEngine.perform(source: app, config: config) { print("  \($0)") }
            print("RESULT_PATH=\(record.clonePath)")
            print("RESULT_BUNDLEID=\(record.bundleIdentifier)")
            exit(0)
        } catch {
            print("ERROR: \(error.localizedDescription)"); exit(2)
        }
    }
}

struct ClonixApp: App {
    @StateObject private var model = CloneViewModel()

    /// In-app updates, served from QStore's appcast. Held for the app's
    /// lifetime; Sparkle checks on launch and then on its own schedule.
    private let updater = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 400, idealWidth: 430, maxWidth: 520)
                .onAppear {
                    model.refresh()
                    // Transparent titlebar + full-size content, so the frosted
                    // panels run edge to edge beneath the window controls.
                    DispatchQueue.main.async {
                        for window in NSApp.windows {
                            window.titlebarAppearsTransparent = true
                            window.titleVisibility = .hidden
                            window.styleMask.insert(.fullSizeContentView)
                            window.isMovableByWindowBackground = true
                            window.center()
                            window.backgroundColor = NSColor(
                                red: 0.106, green: 0.106, blue: 0.114, alpha: 1)
                            window.appearance = NSAppearance(named: .darkAqua)
                        }
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(replacing: .appInfo) {
                Button("About Clonix") { model.route = .about }
                Button("Check for Updates\u{2026}") {
                    updater.checkForUpdates(nil)
                }
            }
        }
    }
}
