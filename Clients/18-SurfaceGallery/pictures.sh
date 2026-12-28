#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Builds the gallery and takes a picture of its window for each page, in light and dark. macOS only.
# The terminal needs the permission to record the screen.
#
#   Clients/18-SurfaceGallery/pictures.sh <out-dir>
set -euo pipefail
OUT=${1:?usage: $0 <out-dir>}
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
APP=$("$(dirname "$0")/app.sh" macos | tail -1)
WORK=$(mktemp -d)
PID=
trap 'rm -rf "$WORK"; [ -z "$PID" ] || kill "$PID" 2>/dev/null || true' EXIT

# The number of the window on screen that belongs to a process.
cat > "$WORK/window.swift" <<'SWIFT'
import CoreGraphics
import Foundation

let pid = Int(CommandLine.arguments[1])!
for _ in 0..<80 {
    let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
    if let own = all.first(where: {
        $0[kCGWindowOwnerPID as String] as? Int == pid && $0[kCGWindowLayer as String] as? Int == 0
    }) {
        print(own[kCGWindowNumber as String] as! Int)
        exit(0)
    }
    usleep(250_000)
}
exit(1)
SWIFT
swiftc -o "$WORK/window" "$WORK/window.swift"

for look in light dark; do
    for page in cards list document; do
        "$APP/Contents/MacOS/SurfaceGallery" -page $page -look $look -inspector YES -ApplePersistenceIgnoreState YES &
        PID=$!
        window=$("$WORK/window" "$PID")
        sleep 2  # The window opens with an animation.
        screencapture -x -o -l "$window" "$OUT/$page-$look.png"
        kill "$PID"
        wait "$PID" 2>/dev/null || true
        PID=
    done
done
ls -l "$OUT"
