#!/bin/sh
# Builds build/tafs.app for macOS 12 and later, Intel and Apple silicon in one binary, with
# the Swift compiler alone (docs/building.md).
#   ARCHS="x86_64"   builds one architecture, for a quick local run
#   CONFIG=debug     builds without optimization
#   PUSH=1           builds alerts with tafs closed in (`-D PUSH`): only for a signed build with its push profile
#                    (scripts/dmg.sh, docs/release.md)
set -eu
cd "$(dirname "$0")/.."

ARCHS="${ARCHS:-x86_64 arm64}"
OPT="-O"
[ "${CONFIG:-release}" = "debug" ] && OPT="-Onone"
FLAGS=""
[ "${PUSH:-0}" = "1" ] && FLAGS="-D PUSH"
OUT=build
APP="$OUT/tafs.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# The SDK, named: the newest this Swift can build SwiftUI with, or $SDK (scripts/sdk.sh).
SDK=$(scripts/sdk.sh)
echo "SDK: $SDK"

# The native libraries, built from pinned source for each architecture (scripts/fido.sh): the
# security key's libfido2, and libsecp256k1 for KIFF's receipts.
# shellcheck disable=SC2086
scripts/fido.sh $ARCHS

# The shared words, the mascot and the iPad's Swift that Core compiles as it is, at the pin.
scripts/shared.sh fetch

SLICES=""
for arch in $ARCHS; do
    echo "Compiling for $arch"
    # shellcheck disable=SC2086
    { find Sources -name '*.swift' | sort; scripts/shared.sh sources; } | xargs swiftc -swift-version 5 -parse-as-library $OPT $FLAGS -sdk "$SDK" \
        -target "$arch-apple-macos12.0" -I "build/fido/$arch/include" -L "build/fido/$arch/lib" \
        -module-name Tafs -o "$OUT/tafs-$arch"
    SLICES="$SLICES $OUT/tafs-$arch"
done

# shellcheck disable=SC2086
lipo -create $SLICES -output "$APP/Contents/MacOS/tafs"
cp App/Info.plist "$APP/Contents/Info.plist"
# The system's permission prompts (microphone, speech, camera) in every language the app declares.
python3 scripts/infoplist-strings.py "$APP/Contents/Resources"

# The shared words of each shipped language and the mascot, as kiff/tafs has them at the pin.
STRINGS="$APP/Contents/Resources/strings"
mkdir -p "$STRINGS"
cp .shared/app/strings/languages.json .shared/app/strings/ages.json "$STRINGS/"
for lang in $(tr -d '[]",:' < .shared/app/strings/languages.json | awk '/shipped/ { for (i = 2; i <= NF; i++) print $i }'); do
    cp -R ".shared/app/strings/$lang" "$STRINGS/$lang"
    ls "$STRINGS/$lang"/*.json > /dev/null
done
[ -d "$STRINGS/en" ] || { echo "No words were copied into the app" >&2; exit 1; }
cp .shared/ios/Shared/Mascot.xcassets/Mascot.imageset/mascot.png "$APP/Contents/Resources/mascot.png"
# The mascot's stills a taf's row draws for its state (Home.Taf.rowFace), as the iPhone bundles them.
for face in idle working needs-you; do
    still=".shared/ios/Tafs/Assets.xcassets/mascot-$face.imageset/mascot-$face.png"
    [ -s "$still" ] || { echo "No $still at the pin: the rows need mascot-$face" >&2; exit 1; }
    cp "$still" "$APP/Contents/Resources/mascot-$face.png"
done
# Talk's face, the Calling still (the shared voice mockup's Talk), as the iPhone bundles it.
calling=".shared/ios/Tafs/Assets.xcassets/mascot-calling.imageset/mascot-calling.png"
[ -s "$calling" ] || { echo "No $calling at the pin: Talk needs mascot-calling" >&2; exit 1; }
cp "$calling" "$APP/Contents/Resources/mascot-calling.png"
# The body stills the moving mascot draws (vectors/mascot-motion.json's body: Talk and the call, Calling), as the
# iPhone bundles them (mascot-body-<state>).
for state in idle calling working needs-you success; do
    body=".shared/docs/brand/mascot/body/$state.png"
    [ -s "$body" ] || { echo "No $body at the pin: the moving mascot needs it" >&2; exit 1; }
    cp "$body" "$APP/Contents/Resources/mascot-body-$state.png"
done
# The app's icon: the iPad's artwork on macOS's icon grid (App/AppIcon.png, 1024 square), at
# every size Finder and the Dock ask for. Info.plist names it (CFBundleIconFile).
SET="$OUT/tafs.iconset"
rm -rf "$SET"
mkdir -p "$SET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" App/AppIcon.png --out "$SET/icon_${size}x${size}.png" > /dev/null
    sips -z $((size * 2)) $((size * 2)) App/AppIcon.png --out "$SET/icon_${size}x${size}@2x.png" > /dev/null
done
iconutil -c icns "$SET" -o "$APP/Contents/Resources/tafs.icns"
rm -rf "$SET"
[ -s "$APP/Contents/Resources/tafs.icns" ] || { echo "The app's icon wasn't made" >&2; exit 1; }
# The licenses of the libraries linked in: libfido2, libcbor, OpenSSL and libsecp256k1.
mkdir -p "$APP/Contents/Resources/licenses"
cp build/fido/licenses/*.txt "$APP/Contents/Resources/licenses/"
echo "Built $APP: $(lipo -archs "$APP/Contents/MacOS/tafs")"
