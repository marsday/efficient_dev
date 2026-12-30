#!/usr/bin/env bash
# 本文件会被 build 复制到 install/mos550_subscriber/scripts/，那边的副本不要直接改。
set -eo pipefail
self_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
# 源码里本文件在 src/<包>/scripts，构建后副本在 install/<包>/scripts，
# 两处离 lib 的层数不一样，哪个在就用哪个。
for lib in "$self_dir/../../../scripts/lib" "$self_dir/../../scripts/lib"; do
    [[ -f "$lib/node.sh" ]] && break
done
source "$lib/node.sh"
source "$lib/venv.sh"

venv=$(resolve_moss550w_venv) || exit 1
# 不 source activate：venv 被挪到别处后，activate 里记的还是旧路径，
# 直接用 venv 自己的解释器，放哪儿都能跑。
start_node mos550_subscriber subscriber "$venv/bin/python"
