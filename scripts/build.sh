#!/usr/bin/env bash
# 构建整个工作区：按 package.xml 的依赖顺序逐包调用各自的 scripts/build.sh。
#
# 参数（会原样传给每个包）：
#   -a            强制 MOS550W_ARM=ON（交叉编译到 Jetson 时用）
#   -r            release 编译，RelWithDebInfo（优化但保留调试信息）
#   不写 -r       默认 Debug
#   --cmake-args  其余 colcon 参数也能透传
#
# 用法：
#   ./scripts/build.sh               # 本机架构 + Debug
#   ./scripts/build.sh -a            # 强制 ARM=ON + Debug（CI 里的默认）
#   ./scripts/build.sh -a -r         # 强制 ARM=ON + release 带调试信息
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
    MOS550W_ORDERED_BUILD=1 "$package_dir/scripts/build.sh" "$@" </dev/null
done <<< "$packages"
