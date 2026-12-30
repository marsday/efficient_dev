#!/usr/bin/env bash
set -eo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/lib/build.sh"
build_package mos550_publisher "$@"
# 这个包发布哪些脚本：跟着产物进 install/mos550_publisher/scripts/
install_package_scripts mos550_publisher run.sh kill.sh
