#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
plutil -lint Info.plist
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
app="白璃桌宠.app"
contents="$work/$app/Contents"
icons="$work/Icon.iconset"
mkdir -p "$icons" "$contents/MacOS" "$contents/Resources"
swiftc -swift-version 6 -O -target arm64-apple-macosx13.0 \
    -module-cache-path "${TMPDIR:-/tmp}/baili-swift-cache" \
    Form.swift Interaction.swift StarModel.swift StarToy.swift Companion.swift WorkServer.swift FlightPath.swift WalkPath.swift PoseTransition.swift Pet.swift SettingsPanel.swift main.swift -o "$contents/MacOS/Baili"
swiftc -swift-version 6 -O -module-cache-path "${TMPDIR:-/tmp}/baili-swift-cache" \
    Form.swift PortraitOutline.swift Portrait.swift -o "$work/prepare"
"$work/prepare" "$contents/Resources"
cp Info.plist "$contents/"
cp -X Assets/halo.png "$contents/Resources/"
cp -X Assets/full-walk.mov "$contents/Resources/"
mkdir -p "$contents/Resources/Tools"
swiftc -swift-version 6 -O -target arm64-apple-macosx13.0 \
    -module-cache-path "${TMPDIR:-/tmp}/baili-swift-cache" Tools/AgentHook.swift -o "$contents/MacOS/LunelleHook"
codesign --force --sign - "$contents/MacOS/LunelleHook"
cp -X Tools/notify.sh Tools/run-task.sh Tools/*.example.json "$contents/Resources/Tools/"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Assets/Icon.png --out "$icons/icon_${size}x${size}.png" >/dev/null
    retina=$((size * 2))
    sips -z "$retina" "$retina" Assets/Icon.png --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$contents/Resources/Icon.icns"
codesign --force --sign - "$work/$app"
codesign --verify --strict "$work/$app"
ditto -c -k --norsrc --keepParent "$work/$app" "$work/白璃桌宠.zip"
unzip -tq "$work/白璃桌宠.zip"
if [[ -d "$app" ]]; then mv "$app" "$work/previous.app"; fi
if ! mv "$work/$app" "$app"; then
    if [[ -d "$work/previous.app" ]]; then mv "$work/previous.app" "$app"; fi
    exit 1
fi
mv "$work/白璃桌宠.zip" 白璃桌宠.zip
