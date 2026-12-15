#!/bin/sh
# Runs the tests, all of them or the parts named (docs/building.md).
#   scripts/test.sh                 every part
#   scripts/test.sh approvals       one part
#   scripts/test.sh --core shell    only the tests that need no Mac (they run on Linux too)
#   scripts/test.sh --compile-all shell     every part's tests built, only shell's run: a change in one part's code can
#                                   break another part's test, which the parts named alone never build
#   scripts/test.sh --compile-only ...      built, not run (CI's Mac check on a push to main)
set -eu
cd "$(dirname "$0")/.."

CORE=0; ALL=0; RUN=1
while :; do
    case "${1:-}" in
        --core) CORE=1; shift ;;
        --compile-all) ALL=1; shift ;;
        --compile-only) RUN=0; shift ;;
        *) break ;;
    esac
done
PARTS="$*"
[ -n "$PARTS" ] || PARTS=$(ls Tests | grep -v '^Runner$')

# The shared words and contracts, at the pin.
scripts/shared.sh fetch

# Swift tells files of one build apart by name: two with the same name don't compile together.
TWICE=$(find Sources Tests -name '*.swift' -exec basename {} \; | sort | uniq -d)
[ -z "$TWICE" ] || { echo "Two files share a name; name each after its part: $TWICE" >&2; exit 2; }

OUT=build/tests
mkdir -p "$OUT"
MAIN="$OUT/main.swift"
FILES="$OUT/files"
: > "$FILES"
printf 'import Foundation\n\nvar suites: [(name: String, tests: [Test])] = []\n' > "$MAIN"
# On a Mac the models read the app's words, which the app sets at launch: here, English.
[ "$CORE" = 1 ] || printf 'Words.app = (try? Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))) ?? Words.app\n' >> "$MAIN"

find Sources/Core Tests/Runner -name '*.swift' | sort >> "$FILES"
# The iPad's Swift that Core compiles as it is (scripts/shared.sh sources).
scripts/shared.sh sources >> "$FILES"
# The app's views are tested on a Mac, without the file that starts the app.
[ "$CORE" = 1 ] || find Sources/App -name '*.swift' -not -path 'Sources/App/entry/*' | sort >> "$FILES"

for part in $PARTS; do
    case "$part" in *[!a-z0-9_]*) echo "No such part: $part" >&2; exit 2 ;; esac
    [ -d "Tests/$part" ] || { echo "No such part: $part" >&2; exit 2; }
    if ls "Tests/$part"/*.swift >/dev/null 2>&1; then
        ls "Tests/$part"/*.swift >> "$FILES"
        echo "suites.append((\"$part\", ${part}Tests))" >> "$MAIN"
    fi
    if [ "$CORE" = 0 ] && ls "Tests/$part/mac"/*.swift >/dev/null 2>&1; then
        ls "Tests/$part/mac"/*.swift >> "$FILES"
        echo "suites.append((\"$part, on a Mac\", ${part}MacTests))" >> "$MAIN"
    fi
done
# Every other part's tests too, built and not run: a type or a call they share with the sources is checked.
if [ "$ALL" = 1 ]; then
    for part in $(ls Tests | grep -v '^Runner$'); do
        case " $PARTS " in *" $part "*) continue ;; esac
        if ls "Tests/$part"/*.swift >/dev/null 2>&1; then ls "Tests/$part"/*.swift >> "$FILES"; fi
        if [ "$CORE" = 0 ] && ls "Tests/$part/mac"/*.swift >/dev/null 2>&1; then ls "Tests/$part/mac"/*.swift >> "$FILES"; fi
    done
fi
echo "exit(run(suites))" >> "$MAIN"
echo "$MAIN" >> "$FILES"

TARGET=""
# On a Mac, the SDK the app is built against, named (scripts/sdk.sh), and with the app's views,
# the native libraries (scripts/fido.sh).
if [ "$(uname)" = "Darwin" ]; then
    TARGET="-target $(uname -m)-apple-macos12.0 -sdk $(scripts/sdk.sh)"
    if [ "$CORE" = 0 ]; then
        scripts/fido.sh
        TARGET="$TARGET -I build/fido/$(uname -m)/include -L build/fido/$(uname -m)/lib"
    fi
fi
# shellcheck disable=SC2086
xargs swiftc -swift-version 5 -Onone $TARGET -module-name TafsTests -o "$OUT/run" < "$FILES"
[ "$RUN" = 0 ] && { echo "Built every test named, not run."; exit 0; }
"$OUT/run"
