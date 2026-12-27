#!/usr/bin/env bash
set -eo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/lib/build.sh"
BUILD_PYTHON="${GRIMLOCK_SUBSCRIBER_VENV:-/opt/grimlock/.venv}/bin/python"
build_package grimlock_subscriber "$@"
