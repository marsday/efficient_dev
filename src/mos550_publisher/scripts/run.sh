#!/usr/bin/env bash
set -eo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/lib/node.sh"
start_node mos550_publisher publisher
