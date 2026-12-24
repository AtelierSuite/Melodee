#!/bin/bash
set -euo pipefail

RESOLVED="${SRCROOT}/Melodee.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
CHECKOUTS="${BUILD_DIR%Build/*}SourcePackages/checkouts"
OUTPUT="${1:-${SRCROOT}/Melodee/Licenses.plist}"

# Package.resolved covers both apps, so packages the app doesn't link are left out by name
case "$OUTPUT" in
    */MelodeeMac/*) UNUSED=" injectableloggers swift-asn1 swift-atomics swift-collections swift-nio variableblurview zoomy " ;;
    *) UNUSED=" swift-asn1 swift-atomics swift-collections swift-crypto swift-log swift-nio swift-sdk swift-system yams " ;;
esac

mkdir -p "$(dirname "$OUTPUT")"

echo '{}' | plutil -convert xml1 -o "$OUTPUT" -
plutil -insert dependencies -array "$OUTPUT"

INDEX=0
append_attribution() {
    plutil -insert "dependencies.$INDEX" -dictionary "$OUTPUT"
    plutil -insert "dependencies.$INDEX.name" -string "$1" "$OUTPUT"
    plutil -insert "dependencies.$INDEX.licenseText" -string "$2" "$OUTPUT"

    INDEX=$((INDEX + 1))
}

append_attribution "LRCLIB" $'Lyrics provided by LRCLIB.\nhttps://lrclib.net/'
append_attribution "MusicBrainz" $'Music metadata provided by MusicBrainz contributors.\nhttps://musicbrainz.org/'
append_attribution "Shazam" $'Music recognition provided by Shazam (Apple).\nhttps://www.shazam.com/'
append_attribution "iTunes" $'Music metadata and artwork provided by iTunes (Apple).\nhttps://itunes.apple.com/'

if [ ! -f "$RESOLVED" ]; then
    echo "warning: Package.resolved not found at $RESOLVED"
    echo "Generated $OUTPUT with $INDEX entries"
    exit 0
fi

if [ ! -d "$CHECKOUTS" ]; then
    echo "warning: SourcePackages/checkouts not found at $CHECKOUTS"
    echo "Generated $OUTPUT with $INDEX entries"
    exit 0
fi

PIN_COUNT=$(plutil -extract pins raw -o - "$RESOLVED")

ENTRIES_TSV=$(mktemp)
trap 'rm -f "$ENTRIES_TSV"' EXIT

for ((i = 0; i < PIN_COUNT; i++)); do
    LOCATION=$(plutil -extract "pins.$i.location" raw -o - "$RESOLVED")
    NAME=${LOCATION%/}
    NAME=${NAME##*/}
    NAME=${NAME%.git}
    [ -z "$NAME" ] && continue

    ACTUAL_DIR=""
    NAME_LOWER=$(printf '%s' "$NAME" | tr '[:upper:]' '[:lower:]')
    case "$UNUSED" in *" $NAME_LOWER "*) continue ;; esac
    for entry in "$CHECKOUTS"/*; do
        [ -d "$entry" ] || continue
        BASE=$(basename "$entry")
        BASE_LOWER=$(printf '%s' "$BASE" | tr '[:upper:]' '[:lower:]')
        if [ "$BASE_LOWER" = "$NAME_LOWER" ]; then
            ACTUAL_DIR=$BASE
            break
        fi
    done

    if [ -z "$ACTUAL_DIR" ]; then
        echo "warning: no checkout directory for $NAME"
        continue
    fi

    LICENSE_PATHS=()
    while IFS= read -r path; do
        LICENSE_PATHS+=("$path")
    done < <(find "$CHECKOUTS/$ACTUAL_DIR" -maxdepth 1 -type f \
        \( -iname 'LICENSE' -o -iname 'LICENSE.*' -o -iname 'LICENSE-*' \) | sort)

    # Some packages (e.g. VLCKit) ship their license as COPYING instead
    if [ "${#LICENSE_PATHS[@]}" -eq 0 ]; then
        while IFS= read -r path; do
            LICENSE_PATHS+=("$path")
        done < <(find "$CHECKOUTS/$ACTUAL_DIR" -maxdepth 1 -type f \
            \( -iname 'COPYING' -o -iname 'COPYING.*' \) | sort)
    fi

    if [ "${#LICENSE_PATHS[@]}" -eq 0 ]; then
        echo "warning: no LICENSE file found for $NAME"
        continue
    fi

    # The Apache License asks for the notices to be included too
    while IFS= read -r path; do
        LICENSE_PATHS+=("$path")
    done < <(find "$CHECKOUTS/$ACTUAL_DIR" -maxdepth 1 -type f -iname 'NOTICE*' | sort)

    DISPLAY_NAME=$ACTUAL_DIR
    [ "$NAME_LOWER" = "swift-sdk" ] && DISPLAY_NAME="MCP Swift SDK"
    SORT_KEY=$(printf '%s' "$ACTUAL_DIR" | tr '[:upper:]' '[:lower:]')
    JOINED_PATHS=$(IFS='|'; printf '%s' "${LICENSE_PATHS[*]}")
    printf '%s\t%s\t%s\n' "$SORT_KEY" "$DISPLAY_NAME" "$JOINED_PATHS" >> "$ENTRIES_TSV"
done

SORTED_TSV=$(mktemp)
sort -t $'\t' -k1,1 "$ENTRIES_TSV" > "$SORTED_TSV"

while IFS=$'\t' read -r _ name paths; do
    IFS='|' read -r -a path_array <<< "$paths"

    if [ "${#path_array[@]}" -gt 1 ]; then
        TEXT=""
        for path in "${path_array[@]}"; do
            BODY=$(tr -d '\000-\010\013\014\016-\037' < "$path")
            if [ -n "$TEXT" ]; then
                TEXT+=$'\n\n'
            fi
            TEXT+="--- $(basename "$path") ---"$'\n'"$BODY"
        done
    else
        TEXT=$(tr -d '\000-\010\013\014\016-\037' < "${path_array[0]}")
    fi

    append_attribution "$name" "$TEXT"
done < "$SORTED_TSV"

rm -f "$SORTED_TSV"

echo "Generated $OUTPUT with $INDEX entries"
