#!/bin/sh
# Copies stage files into the app bundle. Run by the "Copy stage files" build phase.
#
# - stages/game/ (the frozen stops) goes into every build.
# - stages/test/ (without its replays) goes into Debug builds only, which list
#   it as test stages; the UI tests open one.
set -eu
: "${SRCROOT:?copy-stages.sh is run by Xcode, which sets SRCROOT}"
: "${TARGET_BUILD_DIR:?copy-stages.sh is run by Xcode, which sets TARGET_BUILD_DIR}"
: "${UNLOCALIZED_RESOURCES_FOLDER_PATH:?copy-stages.sh is run by Xcode, which sets UNLOCALIZED_RESOURCES_FOLDER_PATH}"
: "${CONFIGURATION:?copy-stages.sh is run by Xcode, which sets CONFIGURATION}"
SOURCE="${SRCROOT}/../stages"
DEST="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/stages"

# The destination is deleted below, so make sure it is the one we mean.
case "$DEST" in
    */../*|*/./*) echo "copy-stages.sh: refusing a destination with . or .. in it: $DEST" >&2; exit 1 ;;
esac
case "$DEST" in
    "$TARGET_BUILD_DIR"/*/stages) ;;
    *) echo "copy-stages.sh: refusing a destination that is not a stages folder inside TARGET_BUILD_DIR: $DEST" >&2; exit 1 ;;
esac

rm -rf "$DEST"
mkdir -p "$DEST/game"
cp "$SOURCE"/game/*.json "$DEST/game/"
if [ "$CONFIGURATION" = "Debug" ]; then
    mkdir -p "$DEST/test"
    cp "$SOURCE"/test/*.json "$DEST/test/"
fi
