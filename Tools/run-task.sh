#!/bin/bash
# 给明确指定的本地任务加上开始和结果通知，保留命令参数、输出和退出码。
set -u
if (( $# == 0 )); then
    echo '用法  bash Tools/run-task.sh swift test' >&2
    exit 64
fi
notify="$(dirname "$0")/notify.sh"
/bin/bash "$notify" testing </dev/null || true
"$@"
result=$?
if (( result == 0 )); then
    /bin/bash "$notify" success </dev/null || true
else
    /bin/bash "$notify" error </dev/null || true
fi
exit "$result"
