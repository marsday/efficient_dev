#!/usr/bin/env bash
# 总停止入口：遍历 install 里每个包自己的 scripts/kill.sh，规则同 run.sh。
#
# 本文件会被 build 复制到 install/scripts/，那里的副本不要直接改。
set -eo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
source "$here/lib/paths.sh"

root=$(resolve_ws_root "$here") || { echo '[kill] 找不到工作区根' >&2; exit 1; }
cd "$root"

shopt -s nullglob
package_scripts=(install/*/scripts/kill.sh)
if ((${#package_scripts[@]} == 0)); then
    echo '[kill] install 里没有包级启停脚本，没有可停的节点。'
    exit 0
fi

status=0
for script in "${package_scripts[@]}"; do
    if ! bash "$script"; then
        echo "[kill] $script 执行失败" >&2
        status=1
    fi
done

exit "$status"
