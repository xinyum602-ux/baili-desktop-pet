#!/bin/bash
# 只转发命令行中的固定状态。忽略客户端通过标准输入附带的上下文。
set -u
case "${1-}" in
    thinking|working|reading|drawing|waiting|success|error|idle) state="$1" ;;
    *) exit 0 ;;
esac
pairing="$HOME/Library/Application Support/local.baili.desktop-pet/pairing-token"
[[ -f "$pairing" && -r "$pairing" ]] || exit 0
token="$(<"$pairing")"
[[ "$token" =~ ^[A-Fa-f0-9]{64}$ ]] || exit 0
# 请求头走管道，避免配对码出现在进程命令行中。
printf 'Authorization: Bearer %s\n' "$token" | /usr/bin/curl -q --silent --noproxy '*' \
    --connect-timeout 0.4 --max-time 1.2 --output /dev/null --header @- \
    --header 'Content-Type: application/json' --data "{\"status\":\"$state\"}" \
    'http://127.0.0.1:17341/notify' || true
exit 0
