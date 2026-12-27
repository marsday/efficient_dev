#!/usr/bin/env bash
set -eo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

status=0
src/grimlock_publisher/scripts/kill.sh || status=1
src/grimlock_subscriber/scripts/kill.sh || status=1
exit "$status"
