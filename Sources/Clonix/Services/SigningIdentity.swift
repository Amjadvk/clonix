import Foundation

/// A local, self-signed code-signing identity that Clonix signs clones with.
///
/// Clones used to be signed ad-hoc. An ad-hoc signature's designated
/// requirement is the exact hash of the code (`cdhash H"…"`), so every time a
/// clone was refreshed to a new version of its original it became, as far as
/// macOS privacy (TCC) is concerned, a different app: Accessibility and Screen
/// Recording grants stayed ticked in System Settings but no longer applied.
///
/// Signing with a stable certificate instead gives a requirement of the form
/// `identifier "<id>" and certificate leaf = H"<cert>"`, which survives every
/// rebuild, so a permission is granted once and sticks.
///
/// The identity lives in its own keychain (not the login keychain) whose
/// password is kept beside it, so the background updater can sign without
/// prompts. The certificate is never regenerated once it exists: a new
/// certificate would invalidate every grant again.
enum SigningIdentity {
    static var dir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Clonix/Signing", isDirectory: true)
    }
    static var keychain: URL { dir.appendingPathComponent("clonix.keychain-db") }
    private static var identityFile: URL { dir.appendingPathComponent("identity") }
    private static var passwordFile: URL { dir.appendingPathComponent(".pw") }

    /// SHA-1 of the signing identity, creating it on first use. Nil if it could
    /// not be created; callers then keep the existing ad-hoc behaviour.
    @discardableResult
    static func ensure(log: (String) -> Void = { _ in }) -> String? {
        let fm = FileManager.default
        if let sha = current() { return sha }

        // An identity file without a working keychain means something removed
        // or broke it after clones were signed. Recreating it would silently
        // reset every permission, so don't; report instead.
        if fm.fileExists(atPath: identityFile.path) {
            log("⚠️ Clonix's signing identity is unavailable; clones keep their current signature.")
            return nil
        }

        // No identity was ever completed: start clean.
        try? fm.removeItem(at: dir)
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        } catch { return nil }

        let scratch = fm.temporaryDirectory.appendingPathComponent("clonix-sign-\(UUID().uuidString)")
        try? fm.createDirectory(at: scratch, withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: scratch) }

        let cnf = scratch.appendingPathComponent("cert.cnf")
        let key = scratch.appendingPathComponent("key.pem")
        let cert = scratch.appendingPathComponent("cert.pem")
        let p12 = scratch.appendingPathComponent("id.p12")
        let config = """
        [req]
        distinguished_name=dn
        x509_extensions=ext
        prompt=no
        [dn]
        CN=Clonix Local Signing
        O=Clonix
        [ext]
        basicConstraints=critical,CA:false
        keyUsage=critical,digitalSignature
        extendedKeyUsage=critical,codeSigning
        """
        guard (try? config.write(to: cnf, atomically: true, encoding: .utf8)) != nil else { return nil }

        let p12Pass = UUID().uuidString
        let kcPass = UUID().uuidString + UUID().uuidString
        let openssl = "/usr/bin/openssl", security = "/usr/bin/security"

        guard Shell.run(openssl, ["req", "-x509", "-newkey", "rsa:2048", "-nodes",
                                  "-keyout", key.path, "-out", cert.path,
                                  "-days", "7300", "-config", cnf.path]).ok,
              Shell.run(openssl, ["pkcs12", "-export", "-inkey", key.path, "-in", cert.path,
                                  "-out", p12.path, "-passout", "pass:\(p12Pass)",
                                  "-name", "Clonix Local Signing"]).ok
        else { log("⚠️ Could not generate a signing certificate."); return nil }

        let kc = keychain.path
        guard Shell.run(security, ["create-keychain", "-p", kcPass, kc]).ok else { return nil }
        _ = Shell.run(security, ["set-keychain-settings", kc])          // never auto-lock
        _ = Shell.run(security, ["unlock-keychain", "-p", kcPass, kc])
        guard Shell.run(security, ["import", p12.path, "-k", kc, "-P", p12Pass,
                                   "-T", "/usr/bin/codesign"]).ok
        else { log("⚠️ Could not import the signing certificate."); return nil }
        // Lets codesign use the key without a confirmation prompt.
        _ = Shell.run(security, ["set-key-partition-list", "-S", "apple-tool:,apple:,codesign:",
                                 "-s", "-k", kcPass, kc])

        guard (try? kcPass.write(to: passwordFile, atomically: true, encoding: .utf8)) != nil else { return nil }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: passwordFile.path)

        guard let sha = findIdentity() else { log("⚠️ Signing identity not found after import."); return nil }
        // Written last: its presence means "clones may already depend on this".
        try? sha.write(to: identityFile, atomically: true, encoding: .utf8)
        log("Created Clonix's local signing identity.")
        return sha
    }

    /// The identity if it exists and is usable right now.
    static func current() -> String? {
        guard let sha = try? String(contentsOf: identityFile, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !sha.isEmpty,
              let pw = try? String(contentsOf: passwordFile, encoding: .utf8),
              Shell.run("/usr/bin/security", ["unlock-keychain", "-p", pw, keychain.path]).ok,
              findIdentity() == sha
        else { return nil }
        return sha
    }

    private static func findIdentity() -> String? {
        // Not "valid identities only": a self-signed certificate is untrusted,
        // which codesign accepts and TCC doesn't care about.
        let out = Shell.run("/usr/bin/security", ["find-identity", "-p", "codesigning", keychain.path]).stdout
        for line in out.split(separator: "\n") where line.contains("Clonix Local Signing") {
            let parts = line.split(separator: " ")
            if parts.count > 1, parts[1].count == 40 { return String(parts[1]) }
        }
        return nil
    }
}
