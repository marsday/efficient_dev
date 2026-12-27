#!/usr/bin/env bash
set -eo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# 订阅者先就绪。发布者启动失败时只撤销本次新启动的订阅者。
subscriber_pid=$(src/grimlock_subscriber/scripts/run.sh)
if ! src/grimlock_publisher/scripts/run.sh >/dev/null; then
    if [[ -n $subscriber_pid ]]; then
        src/grimlock_subscriber/scripts/kill.sh "$subscriber_pid"
    fi
    exit 1
fi
