#!/bin/sh
# Builds the app in Debug and Release for the simulator and checks the bundles:
# the 10 shipped stops are in both; the test stages are in Debug only; and five
# named debug-only strings, listed near the end of this script, are in Debug only.
# It does not check whole screens.
#
#   App/check-bundles.sh [derived-data-folder]
set -e
cd "$(dirname "$0")"
DERIVED="${1:-$(mktemp -d)}"
mkdir -p "$DERIVED"
for CONFIG in Debug Release; do
    xcodebuild -project BreaksNBricks.xcodeproj -scheme BreaksNBricks -configuration "$CONFIG" \
        -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED" build > "$DERIVED/build-$CONFIG.log" 2>&1 \
        || { echo "FAIL: $CONFIG build failed (see $DERIVED/build-$CONFIG.log)"; exit 1; }
done
DEBUG_APP="$DERIVED/Build/Products/Debug-iphonesimulator/BreaksNBricks.app"
RELEASE_APP="$DERIVED/Build/Products/Release-iphonesimulator/BreaksNBricks.app"
fail=0
[ -n "$(ls "$DEBUG_APP/stages/test/"*.json 2>/dev/null)" ] || { echo "FAIL: Debug build has no test stages"; fail=1; }
[ ! -e "$RELEASE_APP/stages/test" ] || { echo "FAIL: Release build contains the test stages"; fail=1; }
for APP in "$DEBUG_APP" "$RELEASE_APP"; do
    n=$(ls "$APP/stages/game/"stage-*.json 2>/dev/null | wc -l | tr -d ' ')
    [ "$n" = "10" ] || { echo "FAIL: $(basename "$(dirname "$APP")") build has $n shipped stops, expected 10"; fail=1; }
done
# Strings that exist only in debug code: each must be in the Debug build and
# not in the Release build.
app_strings() { strings "$1/BreaksNBricks.debug.dylib" "$1/BreaksNBricks" 2>/dev/null || true; }
app_strings "$DEBUG_APP" > "$DERIVED/strings-Debug.txt"
app_strings "$RELEASE_APP" > "$DERIVED/strings-Release.txt"
for NAME in Debug Release; do
    [ -s "$DERIVED/strings-$NAME.txt" ] || { echo "FAIL: can't read the strings in the $NAME build"; fail=1; }
done
while IFS= read -r TEXT; do
    grep -qF -e "$TEXT" "$DERIVED/strings-Debug.txt" || { echo "FAIL: Debug build is missing \"$TEXT\""; fail=1; }
    if grep -qF -e "$TEXT" "$DERIVED/strings-Release.txt"; then echo "FAIL: Release build contains \"$TEXT\""; fail=1; fi
done <<'STRINGS'
Playback speed (debug)
Candidates (debug)
Test stages (debug)
Ball size (debug)
-UITestInstantVolleys
STRINGS
[ $fail -eq 0 ] && echo "ok: both builds have the 10 shipped stops; the test stages and these 5 debug-only strings are in the Debug build and not in Release: playback speed, candidates, test stages, ball size, -UITestInstantVolleys"
exit $fail
