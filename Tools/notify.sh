#!/bin/bash
# 仅 pre / post 交给本地解析器。配对码、原始输入、源码和日志均不写入命令行。
set -u
action="${1-}"
if [[ "${2-}" == --antigravity ]]; then
    case "$action" in
        idle|finish) printf '%s\n' '{"decision":"stop"}' ;;
        *) printf '%s\n' '{}' ;;
    esac
elif [[ "$action" == finish ]]; then
    printf '%s\n' '{}'
fi
pairing="$HOME/Library/Application Support/local.baili.desktop-pet/pairing-token"
[[ -f "$pairing" && -r "$pairing" ]] || exit 0
if [[ "$action" == pre || "$action" == post ]]; then
    directory="$(cd "$(dirname "$0")" && pwd)" || exit 0
    case "$directory" in
        */Contents/Resources/Tools) helper="$directory/../../MacOS/LunelleHook" ;;
        *) helper="$directory/../白璃桌宠.app/Contents/MacOS/LunelleHook" ;;
    esac
    [[ -x "$helper" ]] || exit 0
    action="$("$helper" "$action")" || exit 0
fi
case "$action" in
    thinking|working|reading|drawing|waiting|resume|coding|testing|testEnded|success|error|finish|idle) ;;
    *) exit 0 ;;
esac
token="$(<"$pairing")"
[[ "$token" =~ ^[A-Fa-f0-9]{64}$ ]] || exit 0
printf 'Authorization: Bearer %s\n' "$token" | /usr/bin/curl -q --silent --noproxy '*' \
    --connect-timeout 0.4 --max-time 1.2 --output /dev/null --header @- \
    --header 'Content-Type: application/json' --data "{\"status\":\"$action\"}" \
    'http://127.0.0.1:17341/notify' || true
exit 0
