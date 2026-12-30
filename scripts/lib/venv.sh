#!/usr/bin/env bash
# 找 venv。按顺序试，第一个 bin/python 存在的就用：
#   1. MOS550W_VENV / MOS550W_SUBSCRIBER_VENV —— 显式指定，优先级最高
#   2. <工作区>/.venv           —— 部署环境（install、.venv 在同一层）
#   3. /opt/moss550w/.venv     —— docker 镜像里
#
# 让"工作区相对位置"排在 /opt 前面，同一份脚本就能在两种环境里通用：
# 部署到 $HOME/moss550w 之后，工作区就是那个目录，venv 自然指向 <工作区>/.venv，
# 不会串到镜像里那一份。
#
# 本文件会被 build 复制到 install/scripts/lib/，那里的副本不要直接改。

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/paths.sh"

# 调用方通常已经加载过 lib/node.sh（它设了 workspace），那时直接用；
# 没加载就按本文件位置往上找根。
_moss550w_venv_root=${workspace:-$(resolve_ws_root "$(dirname "${BASH_SOURCE[0]}")")}

resolve_moss550w_venv() {
    local explicit=${MOS550W_VENV:-${MOS550W_SUBSCRIBER_VENV:-}}
    local candidates=()

    [[ -n $explicit ]] && candidates+=("$explicit")
    candidates+=(
        "$_moss550w_venv_root/.venv"
        "/opt/moss550w/.venv"
    )

    local dir
    for dir in "${candidates[@]}"; do
        if [[ -x $dir/bin/python ]]; then
            printf '%s\n' "$dir"
            return 0
        fi
    done

    local tried
    tried=$(printf '%s, ' "${candidates[@]}")
    printf '[venv] 没找到可用的 venv，找过：%s\n' "${tried%, }" >&2
    return 1
}
