#!/usr/bin/env bash
#
# Builds "Hammerspoon 2 Test App.app", the app the integration tests launch instead of Finder or
# Chess (see TestApp.swift next to this script), and "Hammerspoon 2 Test Agent.app", the same app
# as an agent, into the given directory and prints their paths. Does nothing for a bundle that is
# up to date.
#
# An app bundle is only a folder with an executable and an Info.plist, so `swiftc` and a few
# lines here are enough; there is no Xcode target for it. The test target's "Build Test App"
# phase runs this script with $BUILT_PRODUCTS_DIR, so the app sits next to "Hammerspoon 2.app"
# and travels with the build products (TestAppControl.swift looks for it there).
#
# Usage: build-test-app.sh <output directory>
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:?usage: build-test-app.sh <output directory>}"
mkdir -p "$OUT"

SOURCE="$HERE/TestApp.swift"
MIN_MACOS="14.0"

# Builds one bundle of the test app: its name, executable, bundle ID, and any extra Info.plist keys
build_bundle() {
    local name="$1" executable_name="$2" bundle_id="$3" extra_keys="$4"
    local app_bundle="$OUT/$name.app"
    local contents="$app_bundle/Contents"
    local executable="$contents/MacOS/$executable_name"

    if [[ -x "$executable" && ! "$SOURCE" -nt "$executable" && ! "$0" -nt "$executable" ]]; then
        echo "$app_bundle"
        return
    fi

    rm -rf "$app_bundle"
    mkdir -p "$contents/MacOS"

    # Xcode's build settings in the environment (SDKROOT and friends) would mislead swiftc;
    # DEVELOPER_DIR stays, so a build phase uses the Xcode that runs it. Without -target, swiftc
    # targets the host's macOS version, and a VM guest on an older one refuses to launch the app
    env -i PATH="/usr/bin:/bin" HOME="$HOME" ${DEVELOPER_DIR:+DEVELOPER_DIR="$DEVELOPER_DIR"} xcrun swiftc -O -parse-as-library -D TEST_APP \
        -target "$(uname -m)-apple-macos$MIN_MACOS" "$SOURCE" -o "$executable" >&2

    cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>$executable_name</string>
  <key>CFBundleIdentifier</key>
  <string>$bundle_id</string>
  <key>CFBundleName</key>
  <string>$name</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_MACOS</string>
  <key>NSHighResolutionCapable</key>
  <true/>
$extra_keys
</dict>
</plist>
PLIST

    # A sealed ad-hoc signature, like the one hs2vm gives the main app; the linker's alone
    # doesn't cover the Info.plist
    codesign --force --sign - "$app_bundle" >&2
    echo "$app_bundle"
}

build_bundle "Hammerspoon 2 Test App" Hammerspoon2TestApp net.tenshu.Hammerspoon-2.TestApp ""
# The same app as an agent (LSUIElement: no Dock icon), which NSWorkspace posts no launch or
# termination notifications for (#567)
build_bundle "Hammerspoon 2 Test Agent" Hammerspoon2TestAgent net.tenshu.Hammerspoon-2.TestAgent \
    "  <key>LSUIElement</key>
  <true/>"
