#!/usr/bin/env bash
# SPDX-License-Identifier: MPL-2.0
#
# Smoketest build for the apple app — the local equivalent of what
# build/all/run.sh does for apple:
#   1. regenerate Localizable.xcstrings from the localization store
#      (../localizations/keys), like the pipeline does before every build.
#   2. check the SDK's embedded license list still matches Package.resolved.
#   3. check that the route tests' copies of the sdk's local destinations are
#      the sdk's list (sdk tools/localroutescopy).
#   4. build ONNX Runtime for the safety check, which the project links
#      (app/URnetworkSafetyCheck/build.sh; kept once it is built).
#   5. build the URnetwork scheme for iOS and macOS.
# The pipeline archives, signs and uploads; this builds unsigned, so it
# verifies compilation and linking only.
#
# Usage:
#   ./build.sh
#   BUILD_SDK=1 ./build.sh    also rebuild sdk/build/apple/URnetworkSdk.xcframework
#                             from the local sdk/connect/glog trees first
#   URNETWORK_ROOT=<dir>      sibling-repo root (default: parent of this repo)
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="${URNETWORK_ROOT:-$(dirname "$here")}"
derived_data="$here/app/build/DerivedData"

echo "== sync localizations (store -> Localizable.xcstrings)"
(cd "$root/localizations" &&
    { [ -d node_modules ] || npm ci --no-audit --no-fund; } &&
    npm run gen:apple)

echo "== license drift check (Package.resolved vs sdk/license.yml)"
# Account > Settings > Licenses shows the list the SDK embeds. Fail when this
# repo's Swift packages changed without regenerating it (in the sdk repo:
# `go run ./licenses`, then rebuild the xcframework).
go -C "$root/sdk" run ./licenses -check apple

echo "== local routes copy check (the route tests' fixtures vs the sdk's list)"
# The extension reads the sdk's local destinations at run time; the route
# tests feed the real route builder copies of them (TunnelIpv6RoutesTests.swift,
# test-tunnel-local-routes_test.go). Fail when a copy is not the sdk's list in
# the sdk's order, so the tests check the routes the extension installs.
go -C "$root/sdk" run ./tools/localroutescopy apple "$here"

if [ "${BUILD_SDK:-}" ]; then
    echo "== rebuild the apple xcframework from the local sdk/connect/glog trees"
    (cd "$root/sdk/build" && make init build_apple)
fi

echo "== ONNX Runtime for the safety check"
"$here/app/URnetworkSafetyCheck/build.sh"

echo "== xcodebuild URnetwork (iOS)"
(cd "$here/app" && xcodebuild -workspace app.xcodeproj/project.xcworkspace \
    -scheme URnetwork -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$derived_data" \
    CODE_SIGNING_ALLOWED=NO build)

"$root/sdk/build/check_apple_size.sh" \
    --sdk "$root/sdk/build/apple/URnetworkSdk.xcframework" \
    --extension-sdk "$root/sdk/build/apple/URnetworkExtensionSdk.xcframework" \
    --fill-sdk "$root/sdk/build/apple/URnetworkFillSdk.xcframework" \
    --extension "$derived_data/Build/Products/Release-iphoneos/URnetworkVPN.appex"

echo "== xcodebuild URnetwork (macOS)"
(cd "$here/app" && xcodebuild -workspace app.xcodeproj/project.xcworkspace \
    -scheme URnetwork -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$derived_data" \
    CODE_SIGNING_ALLOWED=NO build)

echo "== apple build OK"
