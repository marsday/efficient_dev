#!/usr/bin/env bash
set -eo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/lib/node.sh"
stop_node grimlock_subscriber "$@"
