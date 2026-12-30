#!/bin/bash
#
# Xcode build phase: builds finger and nmap if needed, copies them into the
# app, and signs them with the same identity as the app.

set -euo pipefail

"$SRCROOT/Scripts/build-tools.sh"

OUT="$SRCROOT/ThirdParty/.build/out"
CONTENTS="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH"
RESOURCES="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"

mkdir -p "$CONTENTS/Helpers" "$RESOURCES/nmap" "$RESOURCES/Licenses"
cp -f "$OUT"/nmap/* "$RESOURCES/nmap/"
cp -f "$OUT"/licenses/* "$RESOURCES/Licenses/"

identity="${EXPANDED_CODE_SIGN_IDENTITY:-}"
timestamp="--timestamp=none"
[ "$CONFIGURATION" = Release ] && [ "${identity:--}" != "-" ] && timestamp="--timestamp"

for tool in finger nmap; do
    cp -f "$OUT/bin/$tool" "$CONTENTS/Helpers/$tool"
    if [ "${CODE_SIGNING_ALLOWED:-YES}" = YES ]; then
        codesign --force --options runtime "$timestamp" \
            --identifier "$PRODUCT_BUNDLE_IDENTIFIER.$tool" \
            --sign "${identity:--}" "$CONTENTS/Helpers/$tool"
    fi
done
