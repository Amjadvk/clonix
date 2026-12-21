import Foundation

/// Beta updates for clones of Claude.
///
/// Claude's beta isn't a separate app: it is the same app on another update
/// channel ("latest"), served by the same update service. A clone can download
/// it, but Claude's built-in installer can't install anything into a clone
/// (the update carries the original's identity), so it fails with "Could not
/// locate update bundle for com.clonix.…".
///
/// Clonix does the install step instead. When a clone turns on beta updates in
/// its own settings, Clonix keeps a verified copy of the current beta build and
/// rebuilds that clone from it; other clones, and the original, stay on the
/// normal release. The copy lives in `Sources.noindex` so Spotlight ignores it.
enum BetaChannel {
    /// Apps whose beta channel Clonix knows how to follow.
    private static let supported: Set<String> = ["com.anthropic.claudefordesktop"]

    static var sourcesDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Clonix/Sources.noindex", isDirectory: true)
    }
    static var scriptURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Clonix/clonix-beta.sh")
    }

    /// Where the beta build of this original app is kept, or nil if Clonix
    /// can't follow this app's beta.
    static func betaApp(forOriginal path: String) -> URL? {
        let url = URL(fileURLWithPath: path)
        guard let id = Bundle(url: url)?.bundleIdentifier, supported.contains(id) else { return nil }
        return sourcesDir.appendingPathComponent("\(id)-beta", isDirectory: true)
            .appendingPathComponent(url.lastPathComponent)
    }

    static func installScript() {
        let fm = FileManager.default
        if (try? String(contentsOf: scriptURL, encoding: .utf8)) != script {
            try? script.write(to: scriptURL, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        }
    }

    /// `clonix-beta.sh <beta app path> <original app path> [--force]`
    ///
    /// Asks Claude's update service for the current beta build and, if it is
    /// newer than the copy Clonix has, downloads it, checks it (size, SHA-256,
    /// same bundle identifier and Apple Team ID as the installed original, valid
    /// signature) and swaps it in. Checks at most every 3 hours unless forced.
    static let script = #"""
    #!/bin/bash
    BETA="$1"
    STABLE="$2"
    DIR="$(/usr/bin/dirname "$BETA")"
    PB=/usr/libexec/PlistBuddy
    LOG="$HOME/Library/Logs/Clonix/sync.log"
    # Claude's beta ("latest") update channel.
    CHANNEL="77a14fc4-808e-4345-ac3e-090be671bf94"
    FEED="https://api.anthropic.com/api/desktop/darwin/universal/squirrel/update"
    log() { /bin/mkdir -p "$(/usr/bin/dirname "$LOG")"; echo "$(/bin/date '+%Y-%m-%d %H:%M:%S') beta: $*" >> "$LOG"; }
    ver() { [ -f "$1/Contents/Info.plist" ] && $PB -c "Print :$2" "$1/Contents/Info.plist" 2>/dev/null; }
    json() { echo "$J" | /usr/bin/plutil -extract "$1" raw -o - - 2>/dev/null; }
    team() { /usr/bin/codesign -dv "$1" 2>&1 | /usr/bin/sed -n 's/^TeamIdentifier=//p'; }

    [ -n "$BETA" ] && [ -d "$STABLE" ] || exit 1
    /bin/mkdir -p "$DIR"

    if [ "$3" != "--force" ] && [ -f "$BETA/Contents/Info.plist" ] && [ -f "$DIR/.checked" ] \
       && [ $(( $(/bin/date +%s) - $(/usr/bin/stat -f %m "$DIR/.checked") )) -lt 10800 ]; then
      exit 0
    fi

    LOCK="$DIR/.lock"
    if ! /bin/mkdir "$LOCK" 2>/dev/null; then
      p="$(/bin/cat "$LOCK/pid" 2>/dev/null)"
      if [ -n "$p" ] && kill -0 "$p" 2>/dev/null; then exit 0; fi
      /bin/rm -rf "$LOCK"; /bin/mkdir "$LOCK" 2>/dev/null || exit 0
    fi
    echo $$ > "$LOCK/pid"
    TMP="$DIR/.download"
    trap '/bin/rm -rf "$LOCK" "$TMP"' EXIT

    # An identifier for Clonix's own requests to the update service; not
    # taken from any of your accounts.
    DID="$(/bin/cat "$DIR/.device-id" 2>/dev/null)"
    [ -n "$DID" ] || { DID="$(/usr/bin/uuidgen | /usr/bin/tr 'A-Z' 'a-z')"; echo "$DID" > "$DIR/.device-id"; }
    CUR="$(ver "$BETA" CFBundleShortVersionString)"
    [ -n "$CUR" ] || CUR="$(ver "$STABLE" CFBundleShortVersionString)"

    J="$(/usr/bin/curl -fsS -m 30 "$FEED?device_id=$DID&version=$CUR&os_version=$(/usr/bin/sw_vers -productVersion)&channelUuid=$CHANNEL")" \
      || { log "update service unreachable"; exit 1; }
    /usr/bin/touch "$DIR/.checked"

    NEWV="$(json currentRelease)"
    [ -n "$NEWV" ] || exit 0
    [ "$NEWV" = "$(ver "$BETA" CFBundleShortVersionString)" ] && exit 0
    URL="$(json releases.0.updateTo.url)"
    SHA="$(json releases.0.updateTo.sha256)"
    SIZE="$(json releases.0.updateTo.size)"
    case "$URL" in https://downloads.claude.ai/*) ;; *) log "unexpected download location, skipped"; exit 1 ;; esac
    [ -n "$SHA" ] || { log "no checksum offered, skipped"; exit 1; }

    log "downloading $NEWV"
    /bin/rm -rf "$TMP"; /bin/mkdir -p "$TMP"
    /usr/bin/curl -fsSL -m 3600 -o "$TMP/update.zip" "$URL" || { log "download failed"; exit 1; }
    [ -z "$SIZE" ] || [ "$(/usr/bin/stat -f %z "$TMP/update.zip")" = "$SIZE" ] || { log "size mismatch"; exit 1; }
    [ "$(/usr/bin/shasum -a 256 "$TMP/update.zip" | /usr/bin/cut -d' ' -f1)" = "$SHA" ] || { log "checksum mismatch"; exit 1; }
    /usr/bin/ditto -x -k "$TMP/update.zip" "$TMP/x" || { log "unzip failed"; exit 1; }
    NEW="$(/usr/bin/find "$TMP/x" -maxdepth 2 -name '*.app' -type d | /usr/bin/head -1)"
    [ -n "$NEW" ] || { log "no app in the download"; exit 1; }

    # Must be the same app, from the same developer, intact.
    [ "$(ver "$NEW" CFBundleIdentifier)" = "$(ver "$STABLE" CFBundleIdentifier)" ] || { log "different app, rejected"; exit 1; }
    T="$(team "$STABLE")"
    [ -n "$T" ] && [ "$(team "$NEW")" = "$T" ] || { log "different developer, rejected"; exit 1; }
    /usr/bin/codesign --verify --deep --strict "$NEW" >/dev/null 2>&1 || { log "signature check failed, rejected"; exit 1; }

    /bin/rm -rf "$BETA.old"
    [ -d "$BETA" ] && /bin/mv "$BETA" "$BETA.old"
    /bin/mv "$NEW" "$BETA" && /bin/rm -rf "$BETA.old"
    log "ready: $(ver "$BETA" CFBundleShortVersionString)"
    exit 0
    """#
}
