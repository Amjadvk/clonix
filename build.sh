#!/bin/bash
# Build Clonix and assemble it into a signed .app bundle.
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="Clonix"
BUNDLE_ID="com.clonix.app"
CONFIG="release"
# Bump this for every release. It must also stay ahead of the newest version
# published on the QStore feed (1.2 / build 3 at the time of writing), otherwise
# Sparkle treats the published build as an update and replaces a newer local
# build with the older release.
APP_VERSION="${APP_VERSION:-2.3}"
# A timestamp, so the build number always increases without anyone tracking it.
# This is the number Sparkle compares to decide an update exists; it only has to
# go up, and it is not shown to users.
APP_BUILD="${APP_BUILD:-$(date +%y%m%d%H%M)}"
SU_FEED_URL="${SU_FEED_URL:-https://qstore.pages.dev/apps/clonix/appcast.xml}"
SU_PUBLIC_KEY="${SU_PUBLIC_KEY:-M0oJuHc4OHLR+GvxbI8oOsFmXaA2+gJBgJ6knI2cXzU=}"
BUILD_DIR=".build/${CONFIG}"
APP="${APP_NAME}.app"
CONTENTS="${APP}/Contents"

echo "==> Compiling (${CONFIG})…"
swift build -c "${CONFIG}"

BIN_PATH="$(swift build -c "${CONFIG}" --show-bin-path)"
EXECUTABLE="${BIN_PATH}/${APP_NAME}"
if [[ ! -f "${EXECUTABLE}" ]]; then
  echo "error: built executable not found at ${EXECUTABLE}" >&2
  exit 1
fi

echo "==> Assembling ${APP}…"
rm -rf "${APP}"
mkdir -p "${CONTENTS}/MacOS" "${CONTENTS}/Resources"
cp "${EXECUTABLE}" "${CONTENTS}/MacOS/${APP_NAME}"

echo "==> Embedding Sparkle.framework…"
SPARKLE_FRAMEWORK="$(find .build -maxdepth 4 -name 'Sparkle.framework' -type d | head -n 1)"
if [[ -n "${SPARKLE_FRAMEWORK}" ]]; then
  mkdir -p "${CONTENTS}/Frameworks"
  # ditto preserves the symlink farm inside a versioned framework; cp -R does not.
  ditto "${SPARKLE_FRAMEWORK}" "${CONTENTS}/Frameworks/Sparkle.framework"
  echo "    from ${SPARKLE_FRAMEWORK}"
else
  echo "    warning: Sparkle.framework not found - in-app updates will not work" >&2
fi

echo "==> Generating app icon…"
LOGO="Logo/Clonix Logo.png"
if [[ -f "${LOGO}" ]]; then
  swift scripts/MakeIconFromPNG.swift "${LOGO}" "${CONTENTS}/Resources/AppIcon.icns" || echo "  (icon from logo failed)"
else
  swift scripts/GenerateIcon.swift "${CONTENTS}/Resources/AppIcon.icns" || echo "  (icon generation skipped)"
fi

echo "==> Writing Info.plist…"
cat > "${CONTENTS}/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
    <key>CFBundleExecutable</key><string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${APP_VERSION}</string>
    <key>CFBundleVersion</key><string>${APP_BUILD}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>Clonix</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>

    <!-- In-app updates via QStore. SUPublicEDKey is the store's public signing
         key: Sparkle refuses any update whose signature does not verify
         against it, which is what makes updates safe without Apple
         notarization. -->
    <key>SUFeedURL</key><string>${SU_FEED_URL}</string>
    <key>SUPublicEDKey</key><string>${SU_PUBLIC_KEY}</string>
    <key>SUEnableAutomaticChecks</key><true/>
    <key>SUScheduledCheckInterval</key><integer>86400</integer>
</dict>
</plist>
PLIST

echo "==> Ad-hoc signing (inside out)…"
if [[ -d "${CONTENTS}/Frameworks/Sparkle.framework" ]]; then
  # Sparkle ships helper apps and an XPC service that each need their own
  # signature; --deep does not reliably re-sign those.
  find "${CONTENTS}/Frameworks/Sparkle.framework" \
       \( -name '*.app' -o -name '*.xpc' \) -print0 2>/dev/null |
    while IFS= read -r -d '' nested; do
      codesign --force --sign - --timestamp=none "${nested}" >/dev/null 2>&1 || true
    done
  codesign --force --sign - --timestamp=none \
    "${CONTENTS}/Frameworks/Sparkle.framework" >/dev/null 2>&1 || true
fi
# No --options runtime: hardened runtime enables library validation, which
# requires embedded frameworks to share the app's Team ID. Ad-hoc signatures
# have none, so Sparkle.framework would be rejected and the app would die at
# launch with "Library not loaded ... (code signature ...)".
codesign --force --sign - --timestamp=none "${APP}" \
  || echo "  (codesign reported warnings)"

echo ""
echo "✅ Built ${APP}"

# Optionally replace the installed copy in /Applications. Without this, the
# installed app keeps its old resources (notably the icon) while the build
# directory has the new ones, and macOS shows the stale installed icon
# everywhere: Dock, Launchpad, Finder previews.
INSTALL="${INSTALL:-0}"
for arg in "$@"; do
  [[ "${arg}" == "--install" ]] && INSTALL=1
done

if [[ "${INSTALL}" == "1" ]]; then
  TARGET="/Applications/${APP}"
  echo "==> Installing to ${TARGET}…"
  if pgrep -f "${TARGET}/Contents/MacOS/${APP_NAME}" >/dev/null 2>&1; then
    echo "    quitting the running installed copy…"
    osascript -e "tell application \"${APP_NAME}\" to quit" >/dev/null 2>&1 || true
    sleep 2
  fi
  rm -rf "${TARGET}"
  ditto "${APP}" "${TARGET}"
  xattr -dr com.apple.quarantine "${TARGET}" 2>/dev/null || true
  # Refresh Launch Services and the icon caches so the new icon shows up.
  /System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Support/lsregister \
    -f "${TARGET}" >/dev/null 2>&1 || true
  touch "${TARGET}"
  killall Dock >/dev/null 2>&1 || true
  killall Finder >/dev/null 2>&1 || true
  echo "    installed and icon caches refreshed"
  echo "   Run it with:  open \"${TARGET}\""
else
  echo "   Run it with:  open \"${APP}\""
  echo "   Install to /Applications with:  ./build.sh --install"
fi
