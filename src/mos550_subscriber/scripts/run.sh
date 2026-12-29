#!/usr/bin/env bash
set -eo pipefail
lib=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/lib" && pwd -P)
source "$lib/node.sh"
source "$lib/venv.sh"

venv=$(resolve_moss550w_venv) || exit 1
# 不 source activate：venv 被归档挪到别处之后，activate 里记的还是旧路径，
# 直接用 venv 自己的解释器，放哪儿都能跑。
start_node mos550_subscriber subscriber "$venv/bin/python"
