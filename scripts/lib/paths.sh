#!/usr/bin/env bash
# 定位工作区的根目录。
#
# 同一份脚本有四种落地位置，离根的层数各不相同：
#
#   源码树        <根>/scripts/lib/*.sh
#   源码树入口    <根>/scripts/{run,kill,build}.sh
#   构建产物      <根>/install/scripts/lib/*.sh
#   构建产物入口  <根>/install/scripts/{run,kill}.sh
#
# 所以按"路径尾巴"直接切，不依赖任何文件是否存在——
# install 被删掉、还没重新编译的时候，也能正确算出根。
#
# 用法：root=$(resolve_ws_root "$(dirname "${BASH_SOURCE[0]}")")

resolve_ws_root() {
    local start=${1:-.} probe candidate=""

    probe=$(cd "$start" 2>/dev/null && pwd -P) || return 1

    case $probe in
        */install/scripts/lib) candidate=${probe%/install/scripts/lib} ;;
        */install/scripts)     candidate=${probe%/install/scripts} ;;
        */scripts/lib)         candidate=${probe%/scripts/lib} ;;
        */src/*/scripts)       candidate=${probe%/src/*/scripts} ;;
        */scripts)             candidate=${probe%/scripts} ;;
    esac
    if [[ -n $candidate ]]; then
        printf '%s\n' "$candidate"
        return 0
    fi

    # 尾巴不认识（比如传进来的是某个包自己的 scripts 目录）：往上找 install/setup.bash
    local dir=$probe
    while :; do
        if [[ -f $dir/install/setup.bash ]]; then
            printf '%s\n' "$dir"
            return 0
        fi
        [[ $dir == / ]] && break
        dir=$(dirname "$dir")
    done
    return 1
}
