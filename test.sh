#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="白璃桌宠.app"
codesign --verify --strict "$app"
unzip -tq 白璃桌宠.zip
work="$(mktemp -d "$PWD/.baili-tests-XXXXXX")"
trap 'rm -rf "$work"' EXIT
ditto -x -k 白璃桌宠.zip "$work"
diff -qr "$app" "$work/$app"
codesign --verify --strict "$work/$app/Contents/MacOS/LunelleHook"
# 离线检查任务封装，输出和退出码须与原命令一致。
mkdir -p "$work/home"
runner="$work/$app/Contents/Resources/Tools/run-task.sh"
[[ "$(HOME="$work/home" bash "$runner" /usr/bin/printf '%s' 'Lunelle 2.4')" == 'Lunelle 2.4' ]]
if HOME="$work/home" bash "$runner" /bin/bash -c 'exit 17'; then exit 1; else [[ $? == 17 ]]; fi
cmp Assets/full-walk.mov "$work/$app/Contents/Resources/full-walk.mov"
swiftc -swift-version 6 -O -module-cache-path "${TMPDIR:-/tmp}/baili-swift-cache" \
    Form.swift PortraitOutline.swift Tests/Outline.swift -o "$work/check-outlines"
"$work/check-outlines" "$work/$app/Contents/Resources"
for resource in Tools/notify.sh Tools/run-task.sh Tools/*.example.json; do
    cmp "$resource" "$work/$app/Contents/Resources/$resource"
done

# 独立的测试包和偏好域。只在副本内替换程序，保留实际发布的资源。
contents="$work/$app/Contents"
plutil -replace CFBundleIdentifier -string local.baili.desktop-pet.tests "$contents/Info.plist"
swiftc -swift-version 6 -target arm64-apple-macosx13.0 \
    -module-cache-path "${TMPDIR:-/tmp}/baili-swift-cache" \
    Form.swift Interaction.swift StarModel.swift StarToy.swift Companion.swift WorkServer.swift FlightPath.swift WalkPath.swift PoseTransition.swift Pet.swift SettingsPanel.swift Tests/main.swift -o "$contents/MacOS/Baili"
codesign --force --sign - "$work/$app"
NSUnbufferedIO=YES "$contents/MacOS/Baili"
