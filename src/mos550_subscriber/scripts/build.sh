#!/usr/bin/env bash
set -eo pipefail
lib=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/lib" && pwd -P)
source "$lib/build.sh"
source "$lib/node.sh"
source "$lib/venv.sh"

venv=$(resolve_moss550w_venv) || exit 1
# 构建只发生在容器里，那边 venv 位置固定，activate 不会错位，继续用它拿 pip。
source "$venv/bin/activate"
BUILD_PYTHON=python build_package mos550_subscriber "$@"
# 这个包发布哪些脚本：跟着产物进 install/mos550_subscriber/scripts/
install_package_scripts mos550_subscriber run.sh kill.sh
