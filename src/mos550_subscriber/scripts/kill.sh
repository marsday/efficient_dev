#!/usr/bin/env bash
# 本文件会被 build 复制到 install/mos550_subscriber/scripts/，那边的副本不要直接改。
set -eo pipefail
self_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
for lib in "$self_dir/../../../scripts/lib" "$self_dir/../../scripts/lib"; do
    [[ -f "$lib/node.sh" ]] && break
done
source "$lib/node.sh"

stop_node mos550_subscriber subscriber "$@"
