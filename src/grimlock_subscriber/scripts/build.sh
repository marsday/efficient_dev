#!/usr/bin/env bash
set -eo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/lib/build.sh"

venv="${GRIMLOCK_SUBSCRIBER_VENV:-/opt/grimlock/.venv}"
source "$venv/bin/activate"
BUILD_PYTHON=python build_package grimlock_subscriber "$@"
