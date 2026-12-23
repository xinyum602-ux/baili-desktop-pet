#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
seconds="${1:-0}"
if ! [[ "$seconds" =~ ^[0-9]+$ ]]; then echo '请给出非负整数秒数' >&2; exit 1; fi
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
bundle="$work/白璃桌宠.app"
cp -R 白璃桌宠.app "$bundle"
plutil -replace CFBundleIdentifier -string local.baili.desktop-pet.profile "$bundle/Contents/Info.plist"
swiftc -swift-version 6 -O -target arm64-apple-macosx13.0 \
    -module-cache-path "${TMPDIR:-/tmp}/baili-swift-cache" \
    Form.swift Interaction.swift StarModel.swift StarToy.swift Companion.swift WorkServer.swift FlightPath.swift WalkPath.swift PoseTransition.swift \
    Pet.swift SettingsPanel.swift Tests/Profile/main.swift -o "$bundle/Contents/MacOS/Baili"
codesign --force --sign - "$bundle"
NSUnbufferedIO=YES "$bundle/Contents/MacOS/Baili" "$seconds"
