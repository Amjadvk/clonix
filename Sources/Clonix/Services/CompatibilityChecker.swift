import Foundation

/// Inspects an app to predict how well it clones and surfaces caveats.
enum CompatibilityChecker {
    static func check(_ app: InstalledApp) -> Compatibility {
        let bundle = app.bundleURL
        var reasons: [String] = []
        var level: Compatibility.Level = .green

        // 1. Apple system apps / protected locations → red.
        if app.bundleIdentifier.hasPrefix("com.apple.") {
            reasons.append("Apple system app — uses private frameworks and protected entitlements; a clone will not run as a separate instance.")
            return Compatibility(level: .red, reasons: reasons)
        }

        // 2. Inspect the code signature + entitlements.
        let entitlements = readEntitlements(bundle)

        // Mac App Store apps ARE clonable: Clonix strips the receipt and the
        // team-bound entitlements, which is enough for most of them. Apps that
        // hard-depend on CloudKit or StoreKit are the exception, so this is a
        // warning rather than a block.
        let masReceipt = bundle.appendingPathComponent("Contents/_MASReceipt/receipt")
        let isMAS = FileManager.default.fileExists(atPath: masReceipt.path)
        if isMAS {
            reasons.append("Installed from the Mac App Store. Clonix removes the receipt and the entitlements tied to the original purchase, which works for most apps.")
            reasons.append("In-app purchases, subscriptions, and iCloud sync won’t work in the clone. An app that requires CloudKit at startup may fail to launch.")
            level = max(level, .yellow)
        }

        // Sandboxed apps clone fine, and the sandbox is actually a benefit: the
        // clone gets its own container, so data isolation is complete.
        if (entitlements["com.apple.security.app-sandbox"] as? Bool) == true {
            reasons.append("Sandboxed app: the clone gets its own private container, so its data is fully separate from the original.")
            level = max(level, .yellow)
        }

        // Electron/Chromium (non-sandboxed) → cloned via a launcher, because
        // Chromium refuses to run a locally re-signed copy. The launcher runs the
        // untouched original with its own --user-data-dir (independent profile).
        if ElectronSupport.isElectron(bundle) {
            reasons.append("Electron/Chromium app: cloned as a launcher that runs the original with its own data profile — a fully independent, logged-out account.")
            reasons.append("While running, the window and Dock may show the original app’s name and icon (the data profile is still fully separate).")
            reasons.append("Note: credentials stored in the login Keychain by service name (not bundle id) could be visible to both apps.")
            return Compatibility(level: .yellow, reasons: reasons)
        }

        // Yellow-level entitlement concerns.
        if hasKey(entitlements, prefix: "com.apple.developer.icloud") {
            reasons.append("Uses iCloud — iCloud sync will not work in the clone.")
            level = max(level, .yellow)
        }
        if entitlements["keychain-access-groups"] != nil {
            reasons.append("Uses keychain access groups — shared keychain items may not carry over.")
            level = max(level, .yellow)
        }
        if hasKey(entitlements, prefix: "com.apple.security.application-groups") {
            reasons.append("Uses app groups — group container data won't be shared with the clone.")
            level = max(level, .yellow)
        }
        // Provisioning-profile features can't survive ad-hoc signing, so Clonix
        // strips them; the clone still launches but loses these capabilities.
        var lostFeatures: [String] = []
        if entitlements["com.apple.developer.aps-environment"] != nil { lostFeatures.append("push notifications") }
        if entitlements["com.apple.developer.in-app-payments"] != nil { lostFeatures.append("Apple Pay") }
        if entitlements["com.apple.developer.associated-domains"] != nil { lostFeatures.append("universal links") }
        if !lostFeatures.isEmpty {
            reasons.append("These features are tied to the original developer’s certificate and won’t work in the clone: \(lostFeatures.joined(separator: ", ")).")
            level = max(level, .yellow)
        }

        // Hardened runtime → yellow (we drop it when ad-hoc signing).
        if signatureHasHardenedRuntime(bundle) {
            reasons.append("Signed with hardened runtime; the clone is re-signed ad-hoc (fine for local use, not notarized).")
            level = max(level, .yellow)
        }

        if level == .green {
            reasons.append("Non-sandboxed native app. Clones cleanly: independent identity, its own settings, and a separate Launchpad entry.")
        }

        // Keychain-by-service-name advisory (always worth noting for login-based apps).
        reasons.append("Note: credentials stored in the login Keychain by service name (not bundle id) could be visible to both apps.")

        return Compatibility(level: level, reasons: reasons)
    }

    // MARK: - Signature helpers

    private static func readEntitlements(_ bundle: URL) -> [String: Any] {
        // `codesign -d --entitlements - --xml <app>` prints the entitlements plist to stdout.
        let result = Shell.run(Shell.codesign, ["-d", "--entitlements", ":-", "--xml", bundle.path])
        // Newer codesign prints raw plist to stdout with ":-"; older needs "-". Try to parse stdout, fall back to stderr.
        for text in [result.stdout, result.stderr] {
            guard let data = extractPlistData(from: text) else { continue }
            if let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                return plist
            }
        }
        return [:]
    }

    /// codesign may wrap the plist with a leading blob header; find the `<?xml` .. `</plist>` range.
    private static func extractPlistData(from text: String) -> Data? {
        guard let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>") else { return nil }
        let slice = text[start.lowerBound..<end.upperBound]
        return String(slice).data(using: .utf8)
    }

    private static func signatureHasHardenedRuntime(_ bundle: URL) -> Bool {
        let result = Shell.run(Shell.codesign, ["-dv", bundle.path])
        let text = result.stdout + result.stderr
        // The flags line looks like: `CodeDirectory ... flags=0x10000(runtime) ...`
        return text.contains("runtime")
    }

    private static func hasKey(_ dict: [String: Any], prefix: String) -> Bool {
        dict.keys.contains { $0.hasPrefix(prefix) }
    }
}
