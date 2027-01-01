#!/bin/bash
# Puts the engine for AI models on the device itself where Package.swift names it: our build of LiteRT-LM, Apache 2.0, from
# our fork of Google's source (urnetwork/litert-lm, whose PATCHES.md says what differs). build/CLiteRTLM.xcframework is for
# iPhone and iPad, build/CLiteRTLM_mac.xcframework for the Mac. They have to be there before Xcode opens the project. What was
# put there on these pins is kept.
#
# Each comes as <name>.xcframework.zip: from the folder apple/ in the one that UR_ENGINE_FILES_DIR names, or, without that
# variable, from ADDRESS. A file that is missing or off its pin ends this with an error, and no other engine takes its place.
#
# To move to a new version, change the pins together with sidecar's infer_manifest.json, whose engine has to be of the same
# commit.
set -euo pipefail

# the commit of urnetwork/litert-lm that both were built from
COMMIT=0000000000000000000000000000000000000000
# the folder of the release's files, with a / at its end; empty while there is none
ADDRESS=
# the SHA-256 of each zip
PINS="CLiteRTLM 0000000000000000000000000000000000000000000000000000000000000000
CLiteRTLM_mac 0000000000000000000000000000000000000000000000000000000000000000"

here="$(cd "$(dirname "$0")" && pwd)"
out="$here/build"
made="$COMMIT
$PINS"
if [ -d "$out/CLiteRTLM.xcframework" ] && [ -d "$out/CLiteRTLM_mac.xcframework" ] && [ "$(cat "$out/made" 2>/dev/null)" = "$made" ]; then
    echo "the engine for local models is there already: $out"
    exit 0
fi

# all of it is checked and unpacked before anything that was there goes
mkdir -p "$out"
work="$(mktemp -d "$out/new.XXXXXX")"
trap 'rm -rf "$work"' EXIT
while read -r name pin; do
    file="$name.xcframework.zip"
    if [ -n "${UR_ENGINE_FILES_DIR:-}" ]; then
        zip="$UR_ENGINE_FILES_DIR/apple/$file"
        if [ ! -s "$zip" ]; then
            echo "The engine for local models is missing: there is no $zip (urnetwork/litert-lm at $COMMIT)." >&2
            exit 1
        fi
    elif [ -n "$ADDRESS" ]; then
        zip="$work/$file"
        if ! curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 -o "$zip" "$ADDRESS$file"; then
            echo "The engine for local models is missing: $ADDRESS$file can't be fetched." >&2
            exit 1
        fi
    else
        echo "The engine for local models is missing: name the folder that has apple/$file in UR_ENGINE_FILES_DIR (urnetwork/litert-lm at $COMMIT)." >&2
        exit 1
    fi
    sha256="$(shasum -a 256 "$zip" | cut -d' ' -f1)"
    if [ "$sha256" != "$pin" ]; then
        echo "$zip isn't the engine that this app was made for: its SHA-256 is $sha256, and the pin is $pin." >&2
        exit 1
    fi
    ditto -x -k "$zip" "$work/unpacked"
    if [ ! -s "$work/unpacked/$name.xcframework/Info.plist" ]; then
        echo "$zip has no $name.xcframework." >&2
        exit 1
    fi
done <<< "$PINS"

rm -rf "$out/made" "$out/CLiteRTLM.xcframework" "$out/CLiteRTLM_mac.xcframework"
mv "$work/unpacked/CLiteRTLM.xcframework" "$work/unpacked/CLiteRTLM_mac.xcframework" "$out/"
echo "$made" > "$out/made"
echo "the engine for local models: $out"
