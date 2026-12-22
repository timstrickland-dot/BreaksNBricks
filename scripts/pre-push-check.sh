#!/bin/sh
# A convenience check for private text that is about to be published. It catches
# common slips; it is NOT a security boundary. Run it by hand before a push; the
# .githooks/pre-push hook runs it on every push.
#
# It looks in the files of the working tree (tracked, plus untracked files that
# are not ignored) and in the commits being pushed (messages and added lines).
# It fails on:
#   - a local home-folder path (any letter case)
#   - the owner's surname (any letter case), except in the top-level LICENSE and
#     in a top-level README.md line that is exactly
#     "MIT. See `LICENSE`. Copyright (c) <four digits> <holder>.", where the
#     holder is the name on line 3 of LICENSE
#   - line 3 of LICENSE not being "Copyright (c) <four digits> <holder>"
#   - a co-author trailer in a commit message
#   - any value of 4 or more characters from App/Local.xcconfig (read at run
#     time, never stored here, and never printed)
#   - App/Local.xcconfig itself being tracked or ever committed
#   - a git, grep or awk command it depends on failing (an unreadable file, for
#     example), since the check is then incomplete
#
# Which commits it looks at:
#   - A branch the remote already has: the commits after the remote's.
#   - A new branch, or a remote commit this clone doesn't have: every commit that
#     is not on a known branch of the remote being pushed to. When the push goes
#     to a URL and not to a named remote: every commit that is not on a known
#     branch of any remote, so commits already pushed elsewhere are not looked at
#     again.
#   - Run by hand: the commits after the upstream branch, or with no upstream,
#     every commit that is not on a known branch of any remote.
# A merge commit is covered by the commits that make it up, plus the merge's own
# combined diff. The script assumes a solo, mostly linear history.
#
# It does NOT catch:
#   - tokens, keys and passwords
#   - email addresses
#   - team IDs, when there is no App/Local.xcconfig to compare with
#   - anything inside binary files
#   - private text in file names
#   - author and committer names and emails
#   - tag messages
#
# It can be skipped with `git push --no-verify`, and it does not run at all until
# hooks are enabled, once per clone: git config core.hooksPath .githooks
# GitHub push protection is the second layer: turn it on for the repository.
set -u
# Plain bytes: in a UTF-8 locale, grep -I skips a text file that has one byte
# that isn't UTF-8, and awk stops with an error.
export LC_ALL=C
ROOT=$(git rev-parse --show-toplevel) || exit 1
cd "$ROOT" || exit 1

# The forbidden strings are written in pieces so this file never contains them.
P_PATH="/Use""rs/"
P_NAME="Strick""land"
P_TRAILER="Co-Auth""ored-By"
REMOTE=${1:-}

fail=0
problem() { echo "pre-push check FAILED: $1"; fail=1; }

TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT

# Runs grep with these arguments and leaves its output in $TMP/match. True if
# there is a match. A grep error is a problem, not "no match".
found() {
    grep "$@" > "$TMP/match" 2> "$TMP/errors"
    status=$?
    if [ "$status" -gt 1 ]; then problem "grep failed, so the check is incomplete"; cat "$TMP/errors"; fi
    [ "$status" -eq 0 ]
}

# Runs grep with options $1 and pattern $2 on every file in $TMP/files; the output
# goes to $TMP/scan. xargs can't tell "no match" from an error, so each batch
# turns grep's exit 1 (no match) into success; any other failure is a problem.
scan_files() {
    xargs -0 sh -c 'options=$1; pattern=$2; shift 2
        grep "$options" -e "$pattern" -- "$@"
        [ $? -le 1 ]' sh "$1" "$2" < "$TMP/files" > "$TMP/scan" 2> "$TMP/errors" \
        || { problem "grep failed on a file, so the check is incomplete"; cat "$TMP/errors"; }
}

# The files to look in, separated by NULs. Tracked files that were deleted but not
# staged are left out: there is nothing to read.
git ls-files -z --cached --others --exclude-standard > "$TMP/listed" || problem "git ls-files failed"
git ls-files -z --deleted > "$TMP/deleted" || problem "git ls-files failed"
for list in listed deleted; do
    tr '\0' '\n' < "$TMP/$list" > "$TMP/$list-lines" && sort -u "$TMP/$list-lines" > "$TMP/$list-sorted" \
        || problem "can't sort the list of files"
done
comm -23 "$TMP/listed-sorted" "$TMP/deleted-sorted" > "$TMP/present" || problem "can't list the files"
tr '\n' '\0' < "$TMP/present" > "$TMP/files" || problem "can't list the files"
git ls-files > "$TMP/tracked" || problem "git ls-files failed"

# Values from the local signing file. Only values of 4 or more characters.
: > "$TMP/secrets"
if [ -f App/Local.xcconfig ]; then
    awk '/^[[:space:]]*\/\// { next }
        i = index($0, "=") {
            value = substr($0, i + 1)
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
            if (length(value) >= 4) print value
        }' App/Local.xcconfig > "$TMP/secrets" || problem "can't read App/Local.xcconfig"
fi

# The copyright holder, from line 3 of LICENSE.
HOLDER=$(awk 'NR == 3 && /^Copyright \(c\) [0-9][0-9][0-9][0-9] [^ ]/ { print substr($0, 20) }' LICENSE 2>/dev/null)
[ -n "$HOLDER" ] || problem "line 3 of LICENSE is not \"Copyright (c) <year> <holder>\""

# Reads "file:line:text" lines from file $1 and writes those that contain the
# surname and are not allowed to into $TMP/names-found. Allowed: all of LICENSE,
# and the exact README.md line.
forbidden_names() {
    HOLDER=$HOLDER awk -v name="$P_NAME" '
        BEGIN {
            name = tolower(name)
            holder = ENVIRON["HOLDER"]
            start = "MIT. See `LICENSE`. Copyright (c) "
        }
        !index(tolower($0), name) { next }
        /^LICENSE:[0-9]+:/ { next }
        holder != "" && /^README\.md:[0-9]+:/ {
            text = $0
            sub(/^README\.md:[0-9]+:/, "", text)
            year = substr(text, length(start) + 1, 4)
            after = substr(text, index(tolower(text), name) + length(name))
            if (year ~ /^[0-9][0-9][0-9][0-9]$/ && text == start year " " holder "." && !index(tolower(after), name)) next
        }
        { print }' "$1" > "$TMP/names-found" || problem "awk failed, so the check is incomplete"
}

# 1. The local signing file must never be tracked.
if found -E '(^|/)Local\.xcconfig$' "$TMP/tracked"; then
    problem "App/Local.xcconfig is tracked"
fi

# 2. Files in the working tree. -H: a batch of one file must still show its name.
scan_files -HInFi "$P_PATH"
if [ -s "$TMP/scan" ]; then problem "a local path is in a file"; cat "$TMP/scan"; fi
scan_files -HInFi "$P_NAME"
forbidden_names "$TMP/scan"
if [ -s "$TMP/names-found" ]; then problem "the surname is in a file"; cat "$TMP/names-found"; fi
while IFS= read -r v; do
    scan_files -lIF "$v"
    if [ -s "$TMP/scan" ]; then problem "a value from App/Local.xcconfig is in these files (value not shown):"; cat "$TMP/scan"; fi
done < "$TMP/secrets"

# 3. The commits being pushed.
: > "$TMP/commits"
zero=0000000000000000000000000000000000000000
if [ "${PRE_PUSH_STDIN:-}" = 1 ]; then
    # Git passes the remote's name, or the URL when the push names no remote.
    git remote > "$TMP/remotes" || problem "git remote failed"
    known=--remotes
    if [ -n "$REMOTE" ] && found -Fx -e "$REMOTE" "$TMP/remotes"; then known="--remotes=$REMOTE"; fi
    while read -r local_ref local_sha remote_ref remote_sha; do
        [ -z "${local_sha:-}" ] && continue
        [ "$local_sha" = "$zero" ] && continue
        # A new branch, or a remote commit this clone doesn't have (someone else
        # pushed): see "Which commits it looks at" above.
        if [ "$remote_sha" = "$zero" ] || ! git cat-file -e "$remote_sha^{commit}" 2>/dev/null; then
            git rev-list "$local_sha" --not "$known" >> "$TMP/commits" || problem "git rev-list failed for $local_ref"
        else
            git rev-list "$remote_sha..$local_sha" >> "$TMP/commits" || problem "git rev-list failed for $local_ref"
        fi
    done
elif git rev-parse --verify -q HEAD > /dev/null; then
    if git rev-parse --verify -q '@{upstream}' > /dev/null; then
        git rev-list '@{upstream}..HEAD' > "$TMP/commits" || problem "git rev-list failed"
    else
        git rev-list HEAD --not --remotes > "$TMP/commits" || problem "git rev-list failed"
    fi
fi

# Writes the lines a commit adds to $TMP/$2, limited to the paths that follow. The
# "+" marks are cut off: one column, or in a merge's combined diff one for each
# parent (one fewer than the @ signs that start a hunk).
added_lines() {
    commit=$1; out=$2; shift 2
    git show --cc --no-color --no-ext-diff --format= --unified=0 "$commit" -- "$@" > "$TMP/show" \
        || problem "git show failed for commit $short"
    awk '/^diff / { marks = 0; next }
        /^@@/ { match($0, /^@+/); marks = RLENGTH - 1; next }
        marks && /^\+/ { print substr($0, marks + 1) }' "$TMP/show" > "$TMP/$out" \
        || problem "can't read the changes in commit $short"
}

while read -r c; do
    [ -z "$c" ] && continue
    short=$(echo "$c" | cut -c1-7)
    git log -n1 --format=%B "$c" > "$TMP/message" || problem "git log failed for commit $short"
    # -c: for a merge, the files that differ from every parent.
    git diff-tree --root -r -c --no-commit-id --name-only "$c" > "$TMP/names" || problem "git diff-tree failed for commit $short"
    added_lines "$c" added-license ':(top)LICENSE'
    added_lines "$c" added-readme ':(top)README.md'
    added_lines "$c" added-rest ':(top)' ':(top,exclude)LICENSE' ':(top,exclude)README.md'
    cat "$TMP/message" "$TMP/added-license" "$TMP/added-readme" "$TMP/added-rest" > "$TMP/all" \
        || problem "can't read the changes in commit $short"

    if found -iF -e "$P_TRAILER" "$TMP/message"; then
        problem "commit $short has a co-author trailer"
    fi
    if found -E '(^|/)Local\.xcconfig$' "$TMP/names"; then
        problem "commit $short adds or changes App/Local.xcconfig"
    fi
    if found -aiF -e "$P_PATH" "$TMP/all"; then problem "commit $short contains a local path"; fi
    # LICENSE may hold the name, and so may the exact README line; nothing else may.
    {
        awk '{ print "README.md:" NR ":" $0 }' "$TMP/added-readme" \
            && awk '{ print "other:" NR ":" $0 }' "$TMP/message" "$TMP/added-rest"
    } > "$TMP/labeled" || problem "awk failed, so the check is incomplete"
    forbidden_names "$TMP/labeled"
    if [ -s "$TMP/names-found" ]; then problem "commit $short contains the surname"; fi
    while IFS= read -r v; do
        if found -aF -e "$v" "$TMP/all"; then problem "commit $short contains a value from App/Local.xcconfig (value not shown)"; fi
    done < "$TMP/secrets"
done < "$TMP/commits"

if [ "$fail" -eq 0 ]; then
    echo "pre-push check passed ($(wc -l < "$TMP/commits" | tr -d ' ') commits checked)"
fi
exit "$fail"
