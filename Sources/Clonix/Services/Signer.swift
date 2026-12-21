import Foundation

/// Re-signs a cloned bundle ad-hoc, inside-out, preserving entitlements.
///
/// `codesign --deep` is deprecated and signs nested code in the wrong order for
/// complex bundles (Electron helpers, versioned frameworks), which leaves stale
/// signatures and causes launch failures. We instead sign the deepest nested
/// code first, then work outward, applying the original entitlements (so JIT /
/// library-validation flags survive) and finally sign the top-level bundle.
///
/// Entitlements are filtered first: anything scoped to the original developer's
/// Team ID or a provisioning profile cannot be satisfied by an ad-hoc signature,
/// and keeping them makes macOS refuse to spawn the app at all ("Launchd job
/// spawn failed", POSIX 163). See `unsupportedAdHocEntitlement`.
enum Signer {
    /// True for entitlements that an ad-hoc (no Team ID) signature can't carry.
    ///
    /// Anything granted through a provisioning profile, scoped to a Team ID, or
    /// restricted to Apple/App Store distribution has to go, otherwise the app
    /// either fails AMFI validation at spawn or crashes during startup.
    static func unsupportedAdHocEntitlement(_ key: String) -> Bool {
        // Provisioning-profile bound (push, associated domains, Apple Pay,
        // iCloud/CloudKit, StoreKit, …).
        if key.hasPrefix("com.apple.developer.") { return true }
        // Apple-private / App Store distribution restricted.
        if key.hasPrefix("com.apple.private.") { return true }
        if key.hasPrefix("com.apple.smoot.") { return true }      // Apple TV subscriptions
        if key.hasPrefix("com.apple.storekit.") { return true }   // in-app purchase
        switch key {
        case "com.apple.application-identifier",      // team-prefixed app id
             "application-identifier",                // legacy alias of the above
             "aps-environment",                       // legacy alias for push
             "com.apple.security.application-groups", // group container needs team prefix
             "keychain-access-groups",                // ditto
             // Development-only: AMFI requires a real development signature when
             // this is present, so an ad-hoc signed copy is refused at spawn.
             "get-task-allow":
            return true
        default:
            return false
        }
    }

    /// Extract the main executable's entitlements, drop the ones an ad-hoc
    /// signature can't carry, and write the rest to a temp plist.
    /// Returns the file URL (nil if nothing usable remains).
    static func extractEntitlements(from app: URL, log: (String) -> Void = { _ in }) -> URL? {
        let result = Shell.run(Shell.codesign, ["-d", "--entitlements", ":-", "--xml", app.path])
        let text = result.stdout + "\n" + result.stderr
        guard let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>") else { return nil }
        let plistText = String(text[start.lowerBound..<end.upperBound])
        guard let data = plistText.data(using: .utf8),
              let original = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              !original.isEmpty
        else { return nil }

        var kept: [String: Any] = [:]
        var dropped: [String] = []
        for (key, value) in original {
            if unsupportedAdHocEntitlement(key) { dropped.append(key) } else { kept[key] = value }
        }

        if !dropped.isEmpty {
            log("Dropping \(dropped.count) team-bound entitlement(s) that ad-hoc signing can't carry: \(dropped.sorted().joined(separator: ", "))")
        }
        guard !kept.isEmpty else { return nil }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("clonix-ent-\(UUID().uuidString).plist")
        guard let out = try? PropertyListSerialization.data(fromPropertyList: kept, format: .xml, options: 0),
              (try? out.write(to: url)) != nil
        else { return nil }
        return url
    }

    /// Remove artifacts bound to the original developer / App Store purchase:
    /// the embedded provisioning profile and the Mac App Store receipt. Both are
    /// validated against the original bundle id + Team ID, so leaving them in a
    /// renamed, ad-hoc-signed clone is invalid (and would make receipt-checking
    /// apps bail with exit code 173).
    static func removeDeveloperArtifacts(from app: URL, log: (String) -> Void) {
        let fm = FileManager.default
        let profile = app.appendingPathComponent("Contents/embedded.provisionprofile")
        if fm.fileExists(atPath: profile.path) {
            try? fm.removeItem(at: profile)
            log("Removed embedded provisioning profile (tied to the original developer).")
        }
        let receipt = app.appendingPathComponent("Contents/_MASReceipt")
        if fm.fileExists(atPath: receipt.path) {
            try? fm.removeItem(at: receipt)
            log("Removed Mac App Store receipt (tied to the original purchase).")
        }
    }

    /// Perform the inside-out ad-hoc re-sign.
    static func reSign(app: URL, entitlements: URL?, mainExecutableName: String?, log: (String) -> Void) {
        let fm = FileManager.default
        var entArgs: [String] = []
        if let entitlements { entArgs = ["--entitlements", entitlements.path] }

        // 1. Collect nested signable items.
        let signableExtensions: Set<String> = ["framework", "app", "xpc", "dylib", "node", "bundle", "so"]
        var nested: [URL] = []
        if let en = fm.enumerator(at: app, includingPropertiesForKeys: nil) {
            for case let url as URL in en where signableExtensions.contains(url.pathExtension) {
                nested.append(url)
            }
        }
        // Deepest paths first so inner code is signed before its container.
        nested.sort { $0.pathComponents.count > $1.pathComponents.count }

        for item in nested {
            _ = Shell.run(Shell.codesign, ["--force", "--sign", "-"] + entArgs + [item.path])
        }

        // 2. Sign loose Mach-O executables in Contents/MacOS (e.g. a wrapped
        //    ".real" binary that isn't the bundle's main executable).
        let macOSDir = app.appendingPathComponent("Contents/MacOS")
        if let files = try? fm.contentsOfDirectory(at: macOSDir, includingPropertiesForKeys: nil) {
            for f in files where f.lastPathComponent != mainExecutableName {
                _ = Shell.run(Shell.codesign, ["--force", "--sign", "-"] + entArgs + [f.path])
            }
        }

        // 3. Sign the top-level bundle last.
        let result = Shell.run(Shell.codesign, ["--force", "--sign", "-"] + entArgs + [app.path])
        if !result.ok {
            log("⚠️ codesign: \(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }
}
