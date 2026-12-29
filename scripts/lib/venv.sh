#!/usr/bin/env bash
# 找 venv。按顺序试，第一个 bin/python 存在的就用：
#   1. MOS550W_VENV / MOS550W_SUBSCRIBER_VENV —— 显式指定，优先级最高
#   2. <工作区>/.venv           —— 部署环境（install、scripts、.venv 在同一层）
#   3. /opt/moss550w/.venv     —— docker 镜像里
#
# 让"工作区相对位置"排在 /opt 前面，同一份脚本就能在两种环境里通用：
# 部署到 $HOME/moss550w 之后，工作区就是那个目录，venv 自然指向 <工作区>/.venv，
# 不会串到镜像里那一份。
#
# 调用方要么先加载 lib/node.sh（它算了 workspace），要么不设 workspace，
# 这里按本文件位置往上两级自己算。

_moss550w_venv_root=${workspace:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)}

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
