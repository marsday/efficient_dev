#!/usr/bin/env bash
set -eo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
source /opt/ros/humble/setup.bash

# 让 colcon 根据 package.xml 决定顺序，逐包执行各自的构建入口。
packages=$(colcon list --base-paths src --topological-order --paths-only)
if [[ -z "$packages" ]]; then
    echo 'src/ 下没有找到 ROS 2 包。' >&2
    exit 1
fi
while IFS= read -r package_dir; do
    GRIMLOCK_ORDERED_BUILD=1 "$package_dir/scripts/build.sh" "$@" </dev/null
done <<< "$packages"
