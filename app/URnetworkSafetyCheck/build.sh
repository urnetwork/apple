#!/bin/bash
# Builds ONNX Runtime's library for the iPhone, iPad and Mac apps, from its publisher's source and with its publisher's
# own script, into build/framework_out/onnxruntime.xcframework, which Package.swift names. It has to be there before Xcode
# opens the project. Needs a Mac with Xcode, cmake and python3. A library of this version that is there already is kept.
#
# To move to a new version, change VERSION and COMMIT together, and with them what the sdk's checker expects.
set -euo pipefail

# A later version sends its publisher how it is used, on iPhone and Mac too, unless it is built with --no_telemetry. This
# one doesn't, and the check at the end refuses a library that does.
VERSION=1.23.2
# what the tag v$VERSION names: a tag can be moved, a commit can't
COMMIT=a83fc4d58cb48eb68890dd689f94f28288cf2278

here="$(cd "$(dirname "$0")" && pwd)"
out="$here/build"
built="$out/framework_out/onnxruntime.xcframework"
settings="$here/build-settings.json"
# of the commit and the settings: another of either builds anew
made="$COMMIT $(shasum -a 256 "$settings" | cut -d' ' -f1)"

if [ -d "$built" ] && [ "$(cat "$out/made" 2>/dev/null)" = "$made" ]; then
    echo "ONNX Runtime $VERSION is built already: $built"
    exit 0
fi

source="$out/source"
rm -rf "$out/made" "$built"
if [ ! -d "$source/.git" ]; then
    mkdir -p "$source"
    git -C "$source" init -q
    git -C "$source" remote add origin https://github.com/microsoft/onnxruntime.git
fi
git -C "$source" fetch -q --depth 1 origin "$COMMIT"
git -C "$source" checkout -q --force "$COMMIT"
if [ "$(git -C "$source" rev-parse HEAD)" != "$COMMIT" ]; then
    echo "the source isn't $COMMIT" >&2
    exit 1
fi

python3 "$source/tools/ci_build/github/apple/build_apple_framework.py" \
    --config Release --build_dynamic_framework --build_dir "$out" "$settings"

# every part that the apps are built for has to be there, and none may know where its publisher takes reports of use
for part in ios-arm64 ios-arm64_x86_64-simulator macos-arm64_x86_64; do
    library="$built/$part/onnxruntime.framework/onnxruntime"
    if [ ! -e "$library" ]; then
        echo "the library has no part for $part" >&2
        exit 1
    fi
    if LC_ALL=C grep -aq 'events\.data\.microsoft\.com' "$library"; then
        echo "the library for $part reports its use to its publisher" >&2
        exit 1
    fi
done
echo "$made" > "$out/made"
echo "ONNX Runtime $VERSION: $built"
