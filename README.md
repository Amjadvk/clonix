# Clonix

Clone any installed Mac app into an **independent, renamed instance** — its own
name, its own icon (recolored), its own data, and its own entry in Launchpad /
App Library / Dock. Useful for running a second isolated copy of an app (a second
work profile, a separate account, a sandbox for testing).

## Build & run

```bash
./build.sh
open Clonix.app
```

Requires Xcode / the Swift toolchain (built and tested with Xcode 26, Swift 6.3,
Apple Silicon, macOS 26).

## How it works

Clonix picks one of two strategies based on the app.

### Native (non-Electron) apps — full copy
1. **Copies** the bundle with `ditto` (APFS copy-on-write — near-instant).
2. **Rewrites `Info.plist`** with a new `CFBundleIdentifier` (`com.clonix.<slug>`)
   and your custom name — this is what makes macOS treat it as a distinct app.
3. **Recolors the icon** (optional) — hue / monochrome / overlay via Core Image.
   The source icon comes from `NSWorkspace` (so it works even when the icon lives
   in a compiled `Assets.car`), and `CFBundleIconName` is dropped so the recolored
   icon actually wins.
4. **Re-signs ad-hoc, inside-out** (deepest frameworks first), preserving the
   original entitlements.
5. **Registers** with Launch Services; optionally pins to the Dock and launches.

### Electron/Chromium apps — launcher
Electron/Chromium apps **cannot** be copied + re-signed: modern Chromium verifies
its own code signature at startup and refuses to run any locally re-signed copy
(the clone crashes or exits silently — confirmed against Claude, Figma, and a VS
Code fork, with both ad-hoc and self-signed identities). So Clonix instead builds
a small **launcher app** that runs the *untouched* original with its own
`--user-data-dir`. Result: a separate, logged-out profile (independent account),
its own name and recolored icon, its own Launchpad/Dock entry — and it launches
reliably. The launcher forces the host's **native architecture** (detected via
`sysctl hw.optional.arm64`, which is honest even under translation) so a universal
app doesn't fall back to the Rosetta x86_64 slice and run laggy. Caveat: while
running, the window/Dock may show the original app's name and icon; the data
profile is still fully separate.

Every clone is recorded under **My Clones** for one-click Launch / Reveal / Delete.

## Independence

- **Files:** a clone is a full independent copy — deleting/updating the original
  never affects it, and vice-versa.
- **Settings & data:** the new bundle id routes `NSUserDefaults`, Application
  Support, caches, and containers to separate paths. A native app's clone gets
  its own preferences domain automatically.
- **Electron/Chromium apps:** Clonix installs a launcher that forces a private
  `--user-data-dir`, so the clone gets a fully separate profile and its own
  single-instance lock.

## Compatibility (what actually clones)

Clonix inspects each app and shows a traffic light:

| Rating | Apps | Result |
|--------|------|--------|
| 🟢 Green | Non-sandboxed **native** apps (e.g. VLC) | Full copy: independent identity, own settings, separate Launchpad entry. **Verified.** |
| 🟡 Yellow (Electron) | Non-sandboxed **Electron/Chromium** apps (Claude, Slack, VS Code family, Notion, Chrome…) | **Launcher** clone: independent data profile + name + icon, launches reliably. Running window/Dock shows the original's identity. **Verified.** |
| 🟡 Yellow (native) | Hardened-runtime / iCloud / keychain-group apps | Full copy; the named feature may not carry over. |
| 🟡 Yellow (App Store / sandboxed) | **Mac App Store** and **sandboxed** apps (Hidden Bar, X-VPN, Prime Video, ChatGPT…) | Full copy. Clonix removes the receipt and team-bound entitlements. Sandboxed clones get their **own container**, so isolation is complete. In-app purchases, subscriptions, and iCloud sync won't work. **Verified.** |
| 🔴 Red | **Apple system** apps | Blocked — private frameworks and protected entitlements; a clone won't run. |

### Entitlements: why clones need them stripped

An ad-hoc signature has no Team ID, so any entitlement scoped to the original
developer is invalid. Leaving them in place makes macOS refuse to spawn the app
at all (`Launchd job spawn failed`, POSIX 163) with **no crash report**, because
the process never starts. Clonix therefore strips, before re-signing:
`com.apple.developer.*`, `com.apple.private.*`, `com.apple.smoot.*`,
`com.apple.storekit.*`, team-prefixed app ids and their legacy aliases
(`application-identifier`, `aps-environment`), app groups, keychain groups, and
`get-task-allow` (development-only; AMFI rejects it on an ad-hoc signature). It
also deletes the `embedded.provisionprofile` and the `_MASReceipt`.

The trade-off is honest: the clone launches, but the stripped capabilities
(push notifications, Apple Pay, universal links, iCloud sync, in-app purchases)
genuinely stop working, since they require the original developer's certificate.
Apps that *require* CloudKit at startup can't be cloned at all.

### Why Electron uses a launcher

Modern Chromium **verifies its own code signature at startup** and refuses to run
any locally re-signed copy — confirmed against Claude, Figma, and a VS Code fork,
with both ad-hoc *and* a consistent self-signed identity (same cert leaf across
all processes) plus JIT entitlements. It always crashed in `Electron Framework`.
The launcher approach sidesteps this entirely by never touching the original
binary. Making an Electron clone run under a *fully custom* identity (own icon
while running) would require the original developer's certificate, which isn't
possible locally.

### Other caveats

- A few apps hardcode their data path (e.g. VLC uses `org.videolan.vlc`
  regardless of bundle id), so those clones share config with the original.
- Credentials stored in the login Keychain by *service name* (not bundle id) may
  be visible to both apps.
- Clones are ad-hoc signed (not notarized) — fine for local personal use.

## Project layout

```
Package.swift            SPM executable (SwiftUI, macOS 14+)
build.sh                 compile → assemble Clonix.app → generate icon → ad-hoc sign
scripts/GenerateIcon.swift  draws Clonix's own icon
Sources/Clonix/
  Models/                InstalledApp, CloneConfig, CloneRecord, Compatibility
  Services/              AppScanner, CompatibilityChecker, ElectronSupport,
                         Signer, IconProcessor, CloneEngine, CloneStore, DockService, Shell
  ViewModels/            CloneViewModel
  Views/                 ContentView, NewCloneView, AppPickerView, ConfigView,
                         IconEditorView, MyClonesView, ProgressLogView
```

A hidden `--headless-clone <sourceApp.app> <name>` flag runs the engine without
the GUI (used for testing).
