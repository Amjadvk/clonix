import Foundation

/// Keeps every launcher clone on the same version as its original, without the
/// user having to open Clonix or relaunch the clone.
///
/// Launchers used to refresh their runtime only at the moment they were opened
/// through the launcher. A clone left open across an update, or one simply not
/// opened for a while, stayed on the old version indefinitely. A small
/// LaunchAgent now does the refresh in the background:
///
/// - it wakes when an original's Info.plist changes (WatchPaths, a hint only,
///   since an atomically swapped bundle may not keep firing) and every five
///   minutes regardless (the real trigger, which also catches a clone that was
///   open during the update and has since been quit);
/// - a closed clone is refreshed straight away;
/// - an open clone is never touched; the user gets one notification, and the
///   next tick after it quits brings it up to date.
enum AutoUpdater {
    static let label = "com.clonix.updater"

    private static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    private static var supportDir: URL { home.appendingPathComponent("Library/Application Support/Clonix") }
    private static var scriptURL: URL { supportDir.appendingPathComponent("clonix-sync.sh") }
    private static var plistURL: URL { home.appendingPathComponent("Library/LaunchAgents/\(label).plist") }
    private static var domain: String { "gui/\(getuid())" }

    /// Install, update, or remove the agent to match the current clones.
    static func sync(records: [CloneRecord]) {
        let fm = FileManager.default
        let launchers = records.filter { $0.isLauncher == true && $0.stillExists && $0.runtimePath != nil }

        guard !launchers.isEmpty else {
            _ = Shell.run("/bin/launchctl", ["bootout", "\(domain)/\(label)"])
            try? fm.removeItem(at: plistURL)
            return
        }

        // The agent finds each clone's launcher through this file, so it can keep
        // the version Finder shows for the launcher in step.
        for r in launchers {
            let f = URL(fileURLWithPath: r.runtimePath!).appendingPathComponent("launcher.path")
            if (try? String(contentsOf: f, encoding: .utf8)) != r.clonePath {
                try? r.clonePath.write(to: f, atomically: true, encoding: .utf8)
            }
        }

        try? fm.createDirectory(at: supportDir, withIntermediateDirectories: true)
        BetaChannel.installScript()
        let scriptChanged = (try? String(contentsOf: scriptURL, encoding: .utf8)) != syncScript
        if scriptChanged {
            try? syncScript.write(to: scriptURL, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        }

        let watch = Array(Set(launchers.flatMap { r -> [String] in
            var paths = ["\(r.sourcePath)/Contents/Info.plist"]
            if let beta = BetaChannel.betaApp(forOriginal: r.sourcePath) {
                paths.append(beta.appendingPathComponent("Contents/Info.plist").path)
            }
            return paths
        })).sorted()
        let logDir = home.appendingPathComponent("Library/Logs/Clonix")
        try? fm.createDirectory(at: logDir, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": ["/bin/bash", scriptURL.path],
            "RunAtLoad": true,
            "StartInterval": 300,
            "WatchPaths": watch,
            "ProcessType": "Background",
            "LowPriorityIO": true,
            "StandardErrorPath": logDir.appendingPathComponent("sync.err.log").path,
            // Shows "Clonix" rather than "bash" in System Settings ▸ Login Items.
            "AssociatedBundleIdentifiers": ["com.clonix.app"],
        ]
        guard let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        else { return }
        let plistChanged = (try? Data(contentsOf: plistURL)) != data
        if plistChanged {
            try? fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: plistURL, options: .atomic)
        }

        let loaded = Shell.run("/bin/launchctl", ["print", "\(domain)/\(label)"]).ok
        if plistChanged || !loaded {
            _ = Shell.run("/bin/launchctl", ["bootout", "\(domain)/\(label)"])
            _ = Shell.run("/bin/launchctl", ["bootstrap", domain, plistURL.path])
        } else if scriptChanged {
            _ = Shell.run("/bin/launchctl", ["kickstart", "\(domain)/\(label)"])
        }
    }

    /// Run a pass now (e.g. right after Clonix starts), without waiting for the timer.
    static func kick() {
        _ = Shell.run("/bin/launchctl", ["kickstart", "\(domain)/\(label)"])
    }

    // MARK: - The agent

    static let syncScript = #"""
    #!/bin/bash
    # Clonix background updater. Keeps every launcher clone on its original's
    # version. Installed and kept current by Clonix; safe to run at any time.
    ROOT="$HOME/Library/Application Support/Clonix/Runtimes"
    LOG="$HOME/Library/Logs/Clonix/sync.log"
    PB=/usr/libexec/PlistBuddy
    LSREG=/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Support/lsregister
    /bin/mkdir -p "$(/usr/bin/dirname "$LOG")"

    ver()   { [ -f "$1/Contents/Info.plist" ] && $PB -c "Print :$2" "$1/Contents/Info.plist" 2>/dev/null; }
    log()   { echo "$(/bin/date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG"; }
    field() { /usr/bin/sed -n "s/^$1=\"\(.*\)\"\$/\1/p" "$2" | /usr/bin/head -1 | /usr/bin/sed 's/\\"/"/g'; }

    # Keep the log small.
    if [ -f "$LOG" ] && [ "$(/usr/bin/wc -l < "$LOG")" -gt 2000 ]; then
      /usr/bin/tail -500 "$LOG" > "$LOG.tmp" && /bin/mv "$LOG.tmp" "$LOG"
    fi

    # Beta builds. A clone that turned on beta updates in its own settings
    # follows a beta copy Clonix keeps current; a beta copy nobody needs any
    # more is removed.
    BETASCRIPT="$HOME/Library/Application Support/Clonix/clonix-beta.sh"
    SOURCES="$HOME/Library/Application Support/Clonix/Sources.noindex"
    KEEP=""
    for RS in "$ROOT"/*/refresh.sh; do
      [ -f "$RS" ] || continue
      BETA="$(field BETA "$RS")"
      [ -n "$BETA" ] || continue
      DATA="$(field DATA "$RS")"
      CH="$(/usr/bin/plutil -extract preferences.releaseChannel raw -o - "$DATA/claude_desktop_config.json" 2>/dev/null)"
      if [ "$CH" = "latest" ]; then
        KEEP="$KEEP|$BETA|"
        case "$WANTED" in *"|$BETA|"*) ;; *)
          WANTED="$WANTED|$BETA|"
          /bin/bash "$BETASCRIPT" "$BETA" "$(field STABLE "$RS")" ;;
        esac
      elif [ "$(/bin/cat "$(/usr/bin/dirname "$RS")/.built-from" 2>/dev/null)" = "$BETA" ]; then
        KEEP="$KEEP|$BETA|"   # still running a beta build until the normal release catches up
      fi
    done
    for d in "$SOURCES"/*-beta; do
      [ -d "$d" ] || continue
      in_use=0
      for a in "$d"/*.app; do case "$KEEP" in *"|$a|"*) in_use=1 ;; esac; done
      [ "$in_use" = 1 ] || { /bin/rm -rf "$d"; log "beta copy no longer needed, removed"; }
    done

    for RS in "$ROOT"/*/refresh.sh; do
      [ -f "$RS" ] || continue
      RTDIR="$(/usr/bin/dirname "$RS")"
      RTAPP="$(field RTAPP "$RS")"
      NAME="$(field NAME "$RS")"
      ENG="$(field ENGINE "$RS")"
      # Engine 4+ scripts say which build the clone follows (normal or beta)
      # and whether its copy is out of date.
      if [ -n "$ENG" ] && [ "$ENG" -ge 4 ] 2>/dev/null; then
        ORIG="$(/bin/bash "$RS" --origin 2>/dev/null)"
        NEEDS() { /bin/bash "$RS" --needs >/dev/null 2>&1; }
      else
        ORIG="$(field ORIG "$RS")"
        NEEDS() { [ "$(ver "$ORIG" CFBundleVersion)" != "$(ver "$RTAPP" CFBundleVersion)" ] \
                  || { [ -n "$ENG" ] && [ "$(/bin/cat "$RTDIR/.engine" 2>/dev/null)" != "$ENG" ]; }; }
      fi
      [ -n "$ORIG" ] && [ -d "$ORIG" ] && [ -n "$RTAPP" ] || continue
      # A refresh is already in progress (from the launcher).
      [ -d "$RTDIR/.lock" ] && continue
      OV="$(ver "$ORIG" CFBundleVersion)"
      [ -n "$OV" ] || continue
      # Never copy an app while its own updater is still replacing it. Only
      # that app's updater counts: other apps' ShipIt can run for hours.
      OID="$(ver "$ORIG" CFBundleIdentifier)"
      [ -n "$OID" ] && /usr/bin/pgrep -f "/ShipIt $OID" >/dev/null 2>&1 && continue

      STAMP="$(/bin/cat "$RTDIR/.engine" 2>/dev/null)"
      if NEEDS; then
        # Give a just-installed update a minute to settle before copying it.
        age=$(( $(/bin/date +%s) - $(/usr/bin/stat -f %m "$ORIG/Contents/Info.plist") ))
        [ "$age" -lt 60 ] && continue

        # Anything running from the clone's runtime directory (current or old
        # layout) means it is open.
        if /usr/bin/pgrep -f "^$RTDIR/" >/dev/null 2>&1; then
          # Open: never interrupt it. Say so once; the next pass after it quits
          # updates it.
          KEY="$OV-$ENG"
          if [ ! -f "$RTDIR/.notified-$KEY" ]; then
            /bin/rm -f "$RTDIR"/.notified-*
            /usr/bin/touch "$RTDIR/.notified-$KEY"
            log "$NAME: update ready, waiting for it to quit"
            /usr/bin/osascript -e "display notification \"Quit $NAME and it will update automatically.\" with title \"Clonix\" subtitle \"Update ready\"" >/dev/null 2>&1
          fi
          continue
        fi

        log "$NAME: rebuilding (version $(ver "$RTAPP" CFBundleShortVersionString) -> $(ver "$ORIG" CFBundleShortVersionString), engine ${STAMP:-none} -> ${ENG:-none})"
        /bin/bash "$RS" >/dev/null 2>&1
        # refresh.sh is judged by its result, not its exit code.
        OV="$(ver "$ORIG" CFBundleVersion)"
        if [ "$(ver "$RTAPP" CFBundleVersion)" = "$OV" ] && /usr/bin/codesign -v "$RTAPP" >/dev/null 2>&1 \
           && { [ -z "$ENG" ] || [ "$(/bin/cat "$RTDIR/.engine" 2>/dev/null)" = "$ENG" ]; }; then
          log "$NAME: ok"
          /bin/rm -f "$RTDIR"/.notified-*
        else
          log "$NAME: FAILED (will retry)"
          continue
        fi
      fi

      # Keep the version Finder shows for the launcher in step with what runs.
      LAUNCHER="$(/bin/cat "$RTDIR/launcher.path" 2>/dev/null)"
      if [ -n "$LAUNCHER" ] && [ -d "$LAUNCHER" ]; then
        RV="$(ver "$RTAPP" CFBundleShortVersionString)"
        if [ -n "$RV" ] && [ "$RV" != "$(ver "$LAUNCHER" CFBundleShortVersionString)" ]; then
          $PB -c "Set :CFBundleShortVersionString $RV" "$LAUNCHER/Contents/Info.plist" 2>/dev/null \
            && /usr/bin/codesign --force --sign - "$LAUNCHER" >/dev/null 2>&1
          $LSREG -f "$LAUNCHER" >/dev/null 2>&1
        fi
      fi
    done
    exit 0
    """#
}
