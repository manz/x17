#!/bin/sh
# Fails when a tracked file names a rule by an address in a decoder ("AAC 0x...", "0x...'s form").
# Name it by its word, its kit and its fact number instead.  A register offset (+0x98C's) is fine.
cd "$(dirname "$0")/.." || exit 1
hits=$(git grep -nIE "AAC('s)? (q )?0x[0-9A-Fa-f]|(^|[^]+0-9A-Za-z:#[])0x[0-9A-F]{3,4}'s([^A-Za-z]|$)" -- ':!probes/check_names.sh')
case $? in
    0) printf '%s\n' "$hits" "check_names: name these by their word, not by an address" >&2; exit 1 ;;
    1) exit 0 ;;
    *) echo "check_names: git grep failed" >&2; exit 1 ;;
esac
