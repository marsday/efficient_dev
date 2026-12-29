#!/usr/bin/env bash
# 总启动入口，两种布局都支持：
#   源码工作区（有 src/）：逐包交给 src/<包>/scripts/run.sh
#   部署目录（只有 install/）：直接扫 install/<包>/lib/<包>/<入口>
set -eo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
source "$here/lib/node.sh"
source "$here/lib/venv.sh"
cd "$here/.."

status=0

if compgen -G "src/*/scripts/run.sh" >/dev/null; then
    for script in src/*/scripts/run.sh; do
        [[ -f "$script" ]] || continue
        if ! bash "$script"; then
            echo "[run] $script 执行失败" >&2
            status=1
        fi
    done
else
    venv=$(resolve_moss550w_venv) || exit 1
    for entry in install/*/lib/*/*; do
        [[ -f "$entry" && -x "$entry" ]] || continue
        # 入口路径是 install/<包名>/lib/<包名>/<可执行文件>，包名取 install 后面第一段
        package=${entry#install/}
        package=${package%%/*}
        executable=$(basename "$entry")

        if [[ "$(head -c 2 "$entry")" == "#!" ]]; then
            if ! start_node "$package" "$executable" "$venv/bin/python"; then
                echo "[run] $package/$executable 启动失败" >&2
                status=1
            fi
        else
            if ! start_node "$package" "$executable"; then
                echo "[run] $package/$executable 启动失败" >&2
                status=1
            fi
        fi
    done
fi

exit "$status"
