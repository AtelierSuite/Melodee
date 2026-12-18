#!/bin/bash
set -euo pipefail

cd "$CI_PRIMARY_REPOSITORY_PATH"

xcodebuild -resolvePackageDependencies \
    -project Melodee.xcodeproj \
    -scheme Melodee \
    -derivedDataPath "$CI_DERIVED_DATA_PATH"

export SRCROOT="$CI_PRIMARY_REPOSITORY_PATH"
export BUILD_DIR="$CI_DERIVED_DATA_PATH/Build/"

"$CI_PRIMARY_REPOSITORY_PATH/Scripts/generate_licenses.sh"
"$CI_PRIMARY_REPOSITORY_PATH/Scripts/generate_licenses.sh" "$CI_PRIMARY_REPOSITORY_PATH/MelodeeMac/Licenses.plist"

# Public client identifier only. Never embed a server-side API key.
if [[ -n "${LRCLIB_APP_ID:-}" ]]; then
    /usr/bin/plutil -replace LRCLIBAppID -string "$LRCLIB_APP_ID" Melodee/Info.plist
fi
if [[ -n "${LRCLIB_MAC_APP_ID:-}" ]]; then
    /usr/bin/plutil -replace LRCLIBAppID -string "$LRCLIB_MAC_APP_ID" MelodeeMac/Info.plist
fi
