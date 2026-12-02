#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --disable-sandbox
bin=$(swift build -c release --show-bin-path --disable-sandbox)
mkdir -p dist
stage=$(mktemp -d "$PWD/.build/package.XXXXXX")
trap 'rm -rf "$stage"' EXIT

root="$stage/root"
app="$root/Applications/Site Hours.app"
helper=dk.sorenlouv.SiteHours.helper
daemon="$root/Library/LaunchDaemons/$helper.plist"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$root/Library/PrivilegedHelperTools" "$(dirname "$daemon")"
install -m 644 Packaging/Info.plist "$app/Contents/Info.plist"
install -m 755 "$bin/SiteHours" "$app/Contents/MacOS/SiteHours"
install -m 755 "$bin/SiteHoursHelper" "$app/Contents/Helpers/SiteHoursHelper"
identity=${SIGNING_IDENTITY:--}
codesign --force --options runtime --sign "$identity" --identifier "$helper" "$app/Contents/Helpers/SiteHoursHelper"
codesign --force --options runtime --sign "$identity" "$app"
codesign --verify --strict --deep --verbose "$app"

# Install the identical bundled helper at a root-protected path, independent of the GUI's location.
install -m 755 "$app/Contents/Helpers/SiteHoursHelper" "$root/Library/PrivilegedHelperTools/$helper"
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
    --identifier dk.sorenlouv.SiteHours.installer --version 1.0 --install-location / \
    --scripts Packaging/Scripts "$stage/Site Hours.pkg"

# Inspect the actual payload. Never run Installer, launchctl, or a root helper during verification.
pkgutil --expand-full "$stage/Site Hours.pkg" "$stage/expanded"
payload="$stage/expanded/Payload"
codesign --verify --strict --deep "$payload/Applications/Site Hours.app"
cmp "$payload/Library/PrivilegedHelperTools/$helper" "$payload/Applications/Site Hours.app/Contents/Helpers/SiteHoursHelper"
packaged_daemon="$payload/Library/LaunchDaemons/$helper.plist"
test "$(plutil -extract ProgramArguments raw "$packaged_daemon")" = 2
test "$(plutil -extract ProgramArguments.0 raw "$packaged_daemon")" = "/Library/PrivilegedHelperTools/$helper"
packaged_requirement=$(plutil -extract ProgramArguments.1 raw "$packaged_daemon")
test "$packaged_requirement" = "$requirement"
codesign --verify -R "=$packaged_requirement" "$payload/Applications/Site Hours.app"
test -x "$stage/expanded/Scripts/postinstall"
sh -n "$stage/expanded/Scripts/postinstall"
ditto "$app" "dist/Site Hours.app"
mv "$stage/Site Hours.pkg" "dist/Site Hours.pkg"
