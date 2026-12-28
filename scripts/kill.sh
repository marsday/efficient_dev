#!/usr/bin/env bash
set -eo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

status=0
for script in src/*/scripts/kill.sh; do
    [[ -f "$script" ]] || continue
    if ! bash "$script"; then
        echo "[kill] $script 执行失败" >&2
        status=1
    fi
done
exit "$status"
