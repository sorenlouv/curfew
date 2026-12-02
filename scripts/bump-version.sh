#!/bin/bash
# Sets the version of the next public release, such as scripts/bump-version.sh 1.1. Every public
# release gets a new version: see docs/releasing.md. The version must be newer than the current one,
# and the build number goes up by one.
set -euo pipefail
cd "$(dirname "$0")/.."
plist=${CURFEW_INFO_PLIST:-Packaging/Info.plist}

new=${1:-}
if ! [[ "$new" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]]; then
    echo "Usage: scripts/bump-version.sh VERSION, where VERSION is like 1.1 or 1.1.1." >&2
    exit 1
fi
current=$(plutil -extract CFBundleShortVersionString raw "$plist")
build=$(plutil -extract CFBundleVersion raw "$plist")

# Compares as numbers, part by part. A missing part counts as 0, so 1.1 and 1.1.0 are the same version.
newer() {
    local IFS=.
    local -a a=($1) b=($2)
    for i in 0 1 2; do
        if (( ${a[i]:-0} != ${b[i]:-0} )); then (( ${a[i]:-0} > ${b[i]:-0} )); return; fi
    done
    return 1
}
if ! newer "$new" "$current"; then
    echo "$new isn't newer than the current version, $current." >&2
    exit 1
fi

# Edit the two values in place, so the file keeps its layout.
sed -i '' \
    -e "s|<key>CFBundleShortVersionString</key><string>[^<]*</string>|<key>CFBundleShortVersionString</key><string>$new</string>|" \
    -e "s|<key>CFBundleVersion</key><string>[^<]*</string>|<key>CFBundleVersion</key><string>$((build + 1))</string>|" \
    "$plist"
plutil -lint "$plist" >/dev/null
test "$(plutil -extract CFBundleShortVersionString raw "$plist")" = "$new"
test "$(plutil -extract CFBundleVersion raw "$plist")" = "$((build + 1))"
echo "Version $current (build $build) is now $new (build $((build + 1)))."
