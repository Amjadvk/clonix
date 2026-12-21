# Changelog

Core changes to Clonix. Only substantive features and behavior changes are
listed here; minor UI refinements and copy tweaks are omitted.

Each released version gets its own heading. Bump `APP_VERSION` in `build.sh`
when starting a new one.

## 2.3 — 2026-12-03

### Added
- New metal icon themes: Gold, Rose Gold, Champagne, Silver, Platinum, Gunmetal, Bronze and Copper.
- Clone icons and themes can now be changed while the clone is open.
- Claude clones that turn on beta updates in their settings now get beta builds.

### Fixed
- macOS permissions such as Accessibility and Screen Recording now stay granted when a clone updates.
- Clones no longer appear twice in Spotlight search.

## 2.2 — 2026-11-09

### Added
- New custom theme options for clone icons.

## 2.1 — 2026-11-08

### Fixed
- Clones now update themselves in the background. A clone used to refresh only when it was opened through its launcher, so one left open across an update, or not opened for a while, stayed on an old version indefinitely (three Claude clones were found on three different versions). A small background agent now checks every five minutes and whenever the original changes: closed clones are updated straight away, and open clones are never interrupted. You get one notification, and the clone updates as soon as you quit it.
- The launcher and the background updater can no longer refresh the same clone at once: refreshes are locked, and the launcher waits for one in progress.
- The version Finder and "Open With" show for a clone now updates without Clonix having to be opened.

## 2.0 — 2026-10-21

### Fixed
- Clones could get stuck on an older version of the original app. Audit found
  three causes:
  - The launcher decided whether to refresh by comparing file dates, but files in
    a vendor update keep the vendor's build timestamps, which can be older than
    Clonix's last refresh, so updates could be missed. It now compares versions.
  - A clone that stays open across an update never refreshed, because refreshing
    only happens at launch and never while the clone is running. Clonix now marks
    such clones "update available" with a one-click **Update** that quits the clone
    normally, refreshes it, and reopens it.
  - The refresh deleted the working copy before copying the new one, so a failed
    copy could leave a clone unable to start. It now builds first and swaps after.
- Finder's Get Info showed the version a clone was created from rather than the
  version it actually runs. It now tracks the running version.
- Existing clones are upgraded to the new launcher automatically when Clonix
  starts; no rebuild needed.

## 1.9 — 2026-08-19

### Fixed
- Renaming a clone while editing no longer loses its data. The data profile lives
  at `~/Library/Application Support/<clone name>`, so a rename pointed the clone
  at a brand new, empty profile and it came up as a fresh install with the old
  data stranded under the previous name. The existing profile is now carried
  across to the new name, and is never moved on top of real data.

## 1.8 — 2026-08-19

### Changed
- Header and footer rebuilt. The title was being pushed into open space to clear
  the traffic lights; the window now reserves a strip for them so the header sits
  on the normal margin like everything else. The clones screen shows the app icon
  and "My Clones", with a footer carrying the app name, version, and a quiet
  About button (the info icon is gone).
- The window still hugs its content but no longer collapses: a minimum height
  keeps an empty or one-item list looking like a window rather than a sliver.
- The "outdated / Update" action is now "needs rebuild / Rebuild", with a tooltip
  explaining that the clone was made by an older version and rebuilding recreates
  it while keeping its data. It also stays in place on hover instead of being
  swapped out by the Open button, which made it impossible to click.

## 1.7 — 2026-08-19

### Changed
- The window is now a compact single panel instead of a wide multi-pane layout,
  and the app works as a small stepper: the clones you already made are the
  default screen, **New** opens the app list, choosing an app opens the settings,
  and saving returns to the list. Only one thing is on screen at a time.
- The sidebar is gone; About moved to an icon in the title bar.

### Fixed
- Rebuilding a clone no longer silently reverts its icon to the original's
  colour. Rebuild now reopens the settings step pre-filled, so the tint is
  carried over — and can be changed — before saving. Clones created before the
  tint was recorded simply start from Original, and can be recoloured there.

## 1.6 — 2026-08-19

### Fixed
- A clone could still show the **original's** data. The data directory was only
  passed on the command line by the launcher, so any launch macOS made on its own
  — restoring apps at login, or the app relaunching itself after an update — lost
  the flag, and Electron silently fell back to the original app's profile. The
  data directory is now baked into the runtime bundle itself, so every launch
  path uses the clone's profile.
- The runtime copy is now fully rebranded: its Electron helper apps are renamed
  to match the clone, which is what allows the bundle to carry the clone's own
  name and icon. (Renaming the bundle without renaming the helpers is what caused
  the "Unable to find helper app" abort in 1.5.)
- Rebuild now refuses to run while the clone is still open. A process left over
  from the previous build keeps running from the old bundle, and macOS activates
  that stale instance when the clone is opened — which looks exactly like the
  rebuild having done nothing.

### Note
- Two earlier conclusions were wrong and are corrected here: neither re-signing
  an Electron app nor renaming its main executable breaks it. Both crashes came
  from renaming the bundle without renaming its helper apps.

## 1.5 — 2026-08-14

### Fixed
- Opening the original app while a clone was running still showed the clone's
  window and data. Giving the clone's private copy its own *path* in 1.4 was not
  enough: macOS keys app identity off `CFBundleIdentifier`, and the copy still
  carried the original's, so Launch Services, the Dock and Cmd-Tab treated the
  two as one app. The private copy is now re-signed under its own bundle
  identifier, and also takes the clone's name and icon, so the running clone is a
  genuinely distinct app.
- Correction to an earlier finding: Electron/Chromium apps *can* be re-signed.
  The crashes seen in 1.0 came from renaming the main executable for an in-bundle
  wrapper, not from re-signing. Leaving the bundle layout intact and signing
  inside-out works, which is what made the identity fix possible.

### Added
- **Rebuild** action in My Clones. Clones created by an older engine are tagged
  "needs rebuild" and can be recreated in place, keeping their name, location,
  icon tint and existing data profile.

## 1.4 — 2026-08-14

### Fixed
- Opening the original app no longer shows the clone's data. The launcher used to
  run the original's binary directly, so the clone's process belonged to the
  original's bundle and macOS treated them as one app: launching the original
  just activated the running clone, and the two appeared to share a profile.
  Launcher clones now run a private copy of the app at their own path, so each is
  a genuinely separate macOS instance. The copy is made with APFS
  clone-on-write, so it is instant and costs no extra disk, and the launcher
  refreshes it whenever the original changes, so clones still track updates.

### Changed
- Rebuilt the interface as a quiet, dense dark UI in the Raycast idiom: muted
  greys, hairline separation, small radii, compact rows, and a command-bar style
  search. Type stays at normal weights and sizes so layout carries the hierarchy.
  Accent is used sparingly for selection and the primary action; compatibility
  detail is collapsed behind a Details toggle instead of a permanent block.

## 1.3 — 2026-08-06

### Fixed
- Copied clones no longer self-update into the original app. Apps with an
  embedded Sparkle updater shipped with automatic updates enabled, so a clone
  would download the original developer's release and install it over itself,
  silently replacing the clone's name, icon, and identity. `SUFeedURL` is now
  removed and the automatic-update keys are forced off when cloning.

### Note on updates
- **Electron/Chromium clones inherit updates automatically**, because the
  launcher runs the original app's binary. Update the original and the clone
  runs the new version immediately.
- **Copied clones are a snapshot** taken at clone time and do not track the
  original. Re-clone to pick up a new version.

## 1.2 — 2026-08-04

### Added
- `./build.sh --install` replaces the copy in `/Applications` and refreshes the
  Launch Services and icon caches. Without this the installed app kept its old
  resources while the build directory had the new ones, so macOS showed a stale
  icon in the Dock, Launchpad, and Finder previews.

### Changed
- Local build version raised to 1.3, ahead of the newest release on the QStore
  feed (1.2 / build 3). While the local version was lower, the in-app updater
  offered the published release as an "update" and installing it replaced a newer
  local build with the older one, reverting the icon and recent fixes.
- **Mac App Store and sandboxed apps are now clonable.** They were previously
  blocked outright, which was too conservative: stripping the receipt and the
  team-bound entitlements is enough for most of them. Verified working with
  Hidden Bar, X-VPN, Prime Video (Mac Catalyst), and ChatGPT. Sandboxed clones
  get their own private container, so data isolation is complete.
- Only Apple system apps remain blocked. App Store and sandboxed apps are now
  rated yellow with specific caveats instead of red.

### Added
- The Mac App Store receipt (`_MASReceipt`) is removed from clones, since it is
  validated against the original bundle id and purchase.
- Entitlement filter extended to cover the remaining cases that break launch:
  legacy aliases (`application-identifier`, `aps-environment`), Apple-restricted
  prefixes (`com.apple.private.*`, `com.apple.smoot.*`, `com.apple.storekit.*`),
  and `get-task-allow` (a development-only entitlement that AMFI rejects on an
  ad-hoc signature; this alone was blocking Prime Video).

### Known limitation
- Apps that require CloudKit at startup still cannot run as clones (they abort
  with `CKException: containerIdentifier can not be nil`), because iCloud
  containers require the original developer's team. Example: iwallpaper.

## 1.1 — 2026-08-04

### Fixed
- Clones of apps carrying Team-ID or provisioning-bound entitlements (e.g. ChatGPT
  Classic) no longer fail to launch. An ad-hoc signature has no Team ID, so
  keeping entitlements like `com.apple.application-identifier`,
  `com.apple.developer.*`, `com.apple.security.application-groups`, or
  `keychain-access-groups` made macOS refuse to spawn the app entirely
  ("Launchd job spawn failed", POSIX 163). These are now filtered out before
  re-signing, and the original `embedded.provisionprofile` is removed.

### Changed
- Compatibility checker now warns when a clone will lose provisioning-bound
  features (push notifications, Apple Pay, universal links).

## 1.0 — 2026-07-31

### Added
- Custom app icon: the app now uses the provided `Logo/Clonix Logo.png`,
  converted to a full multi-resolution `.icns` at build time (`build.sh` uses the
  logo automatically when present).
- About section in the sidebar (and the "About Clonix" menu item), with app
  info, maker bio, and a LinkedIn link.

### Changed
- Brand direction moved to lime green (app icon and UI accent).

## Pre-release — 2026-07-24

### Fixed
- Electron clones no longer run under Rosetta. The launcher now forces the host's
  native architecture (detected via `sysctl hw.optional.arm64`, which is honest
  even under translation), eliminating the severe lag on Apple Silicon.
- Icon recoloring now applies to apps whose icon lives in a compiled `Assets.car`
  (e.g. Claude). The icon is sourced from what macOS actually displays, and
  `CFBundleIconName` is dropped so the recolored icon wins.

### Changed
- Electron/Chromium apps are now cloned with a non-destructive **launcher**
  strategy: a small app runs the untouched original with its own
  `--user-data-dir`, giving a fully independent data profile that launches
  reliably. This replaces copy + re-sign for these apps, which modern Chromium
  rejects at startup (verified: re-signed Electron clones crash or exit silently,
  under both ad-hoc and self-signed identities).

## Pre-release — 2026-07-23

### Added
- Initial release. Clone any installed Mac app into an independent, renamed
  instance with its own bundle identifier, settings/data, and Launchpad / App
  Library / Dock entry.
- Native (non-Electron) cloning: copy the bundle, rewrite its identity, and
  re-sign ad-hoc inside-out (deepest frameworks first) preserving entitlements.
- Icon customization: recolor the app icon (hue shift, monochrome, color overlay)
  with a color picker and presets.
- Compatibility checker with a traffic-light rating: blocks Mac App Store,
  sandboxed, and Apple system apps; flags entitlement and identity caveats.
- Custom clone location (defaults to `~/Applications/Clonix`, any folder
  selectable), optional Dock pinning, and launch-after-create.
- "My Clones" library to launch, reveal, or delete created clones.
