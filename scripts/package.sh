#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --disable-sandbox
bin=$(swift build -c release --show-bin-path --disable-sandbox)
mkdir -p dist
stage=$(mktemp -d "$PWD/.build/package.XXXXXX")
trap 'rm -rf "$stage"' EXIT

root="$stage/root"
app="$root/Applications/Curfew.app"
helper=dk.sorenlouv.Curfew.helper
daemon="$root/Library/LaunchDaemons/$helper.plist"
# The version lives in Packaging/Info.plist alone. scripts/bump-version.sh raises it for each public release.
version=$(plutil -extract CFBundleShortVersionString raw Packaging/Info.plist)
# The commit the app is built from, shown in About Curfew. Uncommitted changes are marked, and a
# copy of the source without Git history has no commit to show.
revision=$(git rev-parse --short HEAD 2>/dev/null || true)
if [ -n "$revision" ] && [ -n "$(git status --porcelain)" ]; then revision="$revision-dirty"; fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$root/Library/PrivilegedHelperTools" "$(dirname "$daemon")"
install -m 644 Packaging/Info.plist "$app/Contents/Info.plist"
if [ -n "$revision" ]; then plutil -insert CurfewRevision -string "$revision" "$app/Contents/Info.plist"; fi
install -m 755 "$bin/Curfew" "$app/Contents/MacOS/Curfew"
install -m 755 "$bin/CurfewHelper" "$app/Contents/Helpers/CurfewHelper"
identity=${SIGNING_IDENTITY:--}
codesign --force --options runtime --sign "$identity" --identifier "$helper" "$app/Contents/Helpers/CurfewHelper"
codesign --force --options runtime --sign "$identity" "$app"
codesign --verify --strict --deep --verbose "$app"

# Install the identical bundled helper at a root-protected path, independent of the GUI's location.
install -m 755 "$app/Contents/Helpers/CurfewHelper" "$root/Library/PrivilegedHelperTools/$helper"
hash=$(codesign -d --verbose=4 "$app" 2>&1 | sed -n 's/^CDHash=//p')
if ! [[ "$hash" =~ ^[0-9a-f]{40}$ ]]; then
    echo "Missing or invalid app code hash" >&2
    exit 1
fi
requirement="cdhash H\"$hash\""
cp Packaging/helper.plist "$daemon"
plutil -insert ProgramArguments.1 -string "$requirement" "$daemon"
plutil -lint "$daemon" "$app/Contents/Info.plist" Packaging/component.plist
pkgbuild --root "$root" --ownership recommended --component-plist Packaging/component.plist \
    --identifier dk.sorenlouv.Curfew.installer --version "$version" --install-location / \
    --scripts Packaging/Scripts "$stage/Curfew.pkg"

# Inspect the actual payload. Never run Installer, launchctl, or a root helper during verification.
pkgutil --expand-full "$stage/Curfew.pkg" "$stage/expanded"
payload="$stage/expanded/Payload"
codesign --verify --strict --deep "$payload/Applications/Curfew.app"
cmp "$payload/Library/PrivilegedHelperTools/$helper" "$payload/Applications/Curfew.app/Contents/Helpers/CurfewHelper"
packaged_daemon="$payload/Library/LaunchDaemons/$helper.plist"
test "$(plutil -extract ProgramArguments raw "$packaged_daemon")" = 2
test "$(plutil -extract ProgramArguments.0 raw "$packaged_daemon")" = "/Library/PrivilegedHelperTools/$helper"
packaged_requirement=$(plutil -extract ProgramArguments.1 raw "$packaged_daemon")
test "$packaged_requirement" = "$requirement"
codesign --verify -R "=$packaged_requirement" "$payload/Applications/Curfew.app"
packaged_info="$payload/Applications/Curfew.app/Contents/Info.plist"
test "$(plutil -extract CFBundleShortVersionString raw "$packaged_info")" = "$version"
test "$(plutil -extract CurfewRevision raw "$packaged_info" 2>/dev/null || true)" = "$revision"
test -x "$stage/expanded/Scripts/postinstall"
sh -n "$stage/expanded/Scripts/postinstall"
ditto "$app" "dist/Curfew.app"
mv "$stage/Curfew.pkg" "dist/Curfew.pkg"
