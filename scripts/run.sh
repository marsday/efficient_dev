#!/usr/bin/env bash
# 总启动入口：遍历 install 里每个包自己的 scripts/run.sh。
#
# 一个包要起几个可执行程序、各自用哪个解释器，都由那个包自己的脚本决定，
# 这里只管"按顺序把每个包的启动脚本跑一遍"。
#
# 源码树和部署目录走同一套逻辑：
#   源码树里 install/ 是刚构建出来的那份；
#   部署目录里 install/ 是 rsync 过来的那份；
# 两边长得一样，所以不需要再区分开发环境和部署环境。
#
# 本文件会被 build 复制到 install/scripts/，那里的副本不要直接改。
set -eo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
source "$here/lib/paths.sh"

root=$(resolve_ws_root "$here") || { echo '[run] 找不到工作区根' >&2; exit 1; }
cd "$root"

shopt -s nullglob
package_scripts=(install/*/scripts/run.sh)
if ((${#package_scripts[@]} == 0)); then
    echo '[run] install 里没有包级启动脚本，请先执行 scripts/build.sh。' >&2
    exit 1
fi

status=0
for script in "${package_scripts[@]}"; do
    if ! bash "$script"; then
        echo "[run] $script 执行失败" >&2
        status=1
    fi
done

exit "$status"
