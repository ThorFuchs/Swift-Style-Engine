#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Builds the gallery as an app, which SwiftPM doesn't do itself. Prints the path of the bundle.
#
#   Clients/18-SurfaceGallery/app.sh macos
#   Clients/18-SurfaceGallery/app.sh iphonesimulator
#
# Signed ad hoc, for this Mac or the simulator only. Launch arguments: -page cards|list|document, -inspector YES,
# -look light|dark.
set -euo pipefail
cd "$(dirname "$0")"
PLATFORM=${1:-macos}
PRODUCT=SurfaceGallery
OUT="$PWD/.build/app/$PLATFORM"
APP="$OUT/$PRODUCT.app"
rm -rf "$APP"
mkdir -p "$OUT"

plist() { /usr/libexec/PlistBuddy -c "$1" "$INFO" >/dev/null; }

case "$PLATFORM" in
macos)
    swift build -c release --product $PRODUCT >&2
    mkdir -p "$APP/Contents/MacOS"
    cp "$(swift build -c release --show-bin-path)/$PRODUCT" "$APP/Contents/MacOS/"
    INFO="$APP/Contents/Info.plist"
    ;;
iphonesimulator)
    xcodebuild -scheme $PRODUCT -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath "$OUT/DerivedData" build -quiet >&2
    BINARY=$(find "$OUT/DerivedData/Build/Products" -type f -name $PRODUCT -perm +111 -not -path '*.dSYM/*' | head -1)
    mkdir -p "$APP"
    cp "$BINARY" "$APP/$PRODUCT"
    INFO="$APP/Info.plist"
    ;;
*)
    echo "usage: $0 macos|iphonesimulator" >&2
    exit 64
    ;;
esac

# SwiftPM records the oldest supported system as the SDK, and the system then draws the app in the look of that time,
# without Liquid Glass in its bars. The gallery is the reference for the look, so it gets the SDK it was built with.
if [ "$PLATFORM" = macos ]; then
    BINARY="$APP/Contents/MacOS/$PRODUCT" SDK=macosx TARGET=macos OLDEST=15.0
else
    BINARY="$APP/$PRODUCT" SDK=iphonesimulator TARGET=iossim OLDEST=18.0
fi
xcrun vtool -set-build-version $TARGET $OLDEST "$(xcrun --sdk $SDK --show-sdk-version)" -replace \
    -output "$BINARY" "$BINARY" >&2

plist "Add :CFBundleIdentifier string local.swift-styles.$PRODUCT"
plist "Add :CFBundleName string $PRODUCT"
plist "Add :CFBundleExecutable string $PRODUCT"
plist "Add :CFBundlePackageType string APPL"
plist "Add :CFBundleShortVersionString string 0.1.0"
plist "Add :CFBundleVersion string 1"
if [ "$PLATFORM" = macos ]; then
    plist "Add :LSMinimumSystemVersion string 15.0"
    plist "Add :NSHighResolutionCapable bool true"
else
    plist "Add :MinimumOSVersion string 18.0"
    plist "Add :CFBundleSupportedPlatforms array"
    plist "Add :CFBundleSupportedPlatforms:0 string iPhoneSimulator"
    plist "Add :UIDeviceFamily array"
    plist "Add :UIDeviceFamily:0 integer 1"
    plist "Add :UIDeviceFamily:1 integer 2"
    plist "Add :UILaunchScreen dict"
    plist "Add :UIApplicationSceneManifest dict"
    plist "Add :UIApplicationSceneManifest:UIApplicationSupportsMultipleScenes bool true"
    plist "Add :UISupportedInterfaceOrientations array"
    for o in Portrait LandscapeLeft LandscapeRight PortraitUpsideDown; do
        plist "Add :UISupportedInterfaceOrientations: string UIInterfaceOrientation$o"
    done
fi
codesign --force --sign - "$APP" >&2
echo "$APP"
