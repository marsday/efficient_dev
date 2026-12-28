#!/usr/bin/env bash
set -eo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/lib/node.sh"

venv="${GRIMLOCK_SUBSCRIBER_VENV:-/opt/grimlock/.venv}"
source "$venv/bin/activate"
start_node grimlock_subscriber subscriber python
