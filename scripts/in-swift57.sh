#!/bin/sh
# Runs a command in Swift 5.7's image (scripts/swift57-image.sh, named in SWIFT57), in this checkout, as the jobs that
# need no Mac do: python3 is added where the image has none, for the builder and shape checks.
set -eu
: "${SWIFT57:?scripts/swift57-image.sh names the image first}"
exec docker run --rm -v "$PWD:$PWD" -w "$PWD" -e PARTS -e GH_TOKEN "$SWIFT57" sh -c \
    'command -v python3 > /dev/null || { apt-get update -qq && apt-get install -y -qq python3 > /dev/null; }; exec "$@"' sh "$@"
