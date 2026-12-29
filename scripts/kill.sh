#!/usr/bin/env bash
# 总停止入口，两种布局都支持，规则同 run.sh。
set -eo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
source "$here/lib/node.sh"
cd "$here/.."

status=0

if compgen -G "src/*/scripts/kill.sh" >/dev/null; then
    for script in src/*/scripts/kill.sh; do
        [[ -f "$script" ]] || continue
        if ! bash "$script"; then
            echo "[kill] $script 执行失败" >&2
            status=1
        fi
    done
else
    declare -A seen=()
    for entry in install/*/lib/*/*; do
        [[ -f "$entry" && -x "$entry" ]] || continue
        package=${entry#install/}
        package=${package%%/*}
        if [[ -n ${seen[$package]:-} ]]; then
            continue
        fi
        seen[$package]=1
        if ! stop_node "$package"; then
            status=1
        fi
    done
fi

exit "$status"
