#!/bin/sh
# The commerce contract this app reads at its pin is kiff/tafs main's, exactly: contracts/commerce-v1.json
# and the folder contracts/commerce-v1-fixtures/ (kiff/tafs docs/commerce.md, "Versioning and tests").
# The shared words and the other contracts may trail main by the drift rule; the commerce contract may not,
# so every screen draws the version kiff/tafs serves.
#   scripts/commerce-contract.sh          passes when the contract at shared.pin is main's, or main has none yet
# Needs GH_TOKEN for the GitHub API (read only).
set -eu
REPO=kiff/tafs
PIN="${1:-}"
PINFILE="$(dirname "$0")/../shared.pin"
if [ -z "$PIN" ]; then
    PIN=`tr -d ' \t\r\n' < "$PINFILE"`
fi
case "$PIN" in
    *[!0-9a-f]*|"") echo "The pin is not a commit id" >&2; exit 2 ;;
esac
[ "${#PIN}" = 40 ] || { echo "The pin is not a full commit id (40 characters)" >&2; exit 2; }

# The git object ids of the contract file and the fixtures folder at a commit: equal ids, equal bytes.
objects() {
    gh api "repos/$REPO/contents/contracts?ref=$1" \
        --jq '[.[] | select(.name == "commerce-v1.json" or .name == "commerce-v1-fixtures") | "\(.name)=\(.sha)"] | sort | join(" ")'
}

MAIN=$(objects main)
if [ -z "$MAIN" ]; then
    echo "$REPO main has no commerce contract yet: nothing to match."
    exit 0
fi
PINNED=$(objects "$PIN")
if [ "$PINNED" = "$MAIN" ]; then
    echo "The commerce contract at the pin is $REPO main's: $MAIN"
    exit 0
fi
echo "The commerce contract at the pin ($PIN) isn't $REPO main's."
echo "  at the pin: ${PINNED:-none}"
echo "  on main:    $MAIN"
echo "Move the pin to main's commit, in a pull request of its own."
exit 1
