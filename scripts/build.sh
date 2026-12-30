#!/usr/bin/env bash
# 构建整个工作区：按 package.xml 的依赖顺序逐包调用各自的 scripts/build.sh。
#
# 参数：
#   --clean       只清理：删掉 build/ 和 install/ 后退出，不编译
#   -a            强制 MOS550W_ARM=ON（交叉编译到 Jetson 时用）
#   -r            release 编译，RelWithDebInfo（优化但保留调试信息）
#   不写 -r       默认 Debug
#   --cmake-args  其余 colcon 参数也能透传
#
# --clean 只在总入口处理，不会传给各包的脚本和 colcon。
# log/ 不删：里面既有 colcon 的构建日志，也有 log/nodes 下的节点运行记录。
#
# 用法：
#   ./scripts/build.sh               # 本机架构 + Debug
#   ./scripts/build.sh -a            # 强制 ARM=ON + Debug（CI 里的默认）
#   ./scripts/build.sh -a -r         # 强制 ARM=ON + release 带调试信息
#   ./scripts/build.sh --clean       # 只删掉 build/ 和 install/，不编译
#   ./scripts/build.sh --clean && ./scripts/build.sh -a   # 清干净再全量编
set -eo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
source "$here/lib/paths.sh"

root=$(resolve_ws_root "$here") || { echo '[build] 找不到工作区根' >&2; exit 1; }
# 根一定是个含 src/ 的目录，算错了就在这里停下，别再去 /install 下乱建目录
[[ -d $root/src ]] || { echo "[build] $root 下没有 src/，根目录算错了" >&2; exit 1; }

# --clean 只由本脚本认，摘出来不往下传
clean=0
forward=()
for arg in "$@"; do
    case $arg in
        --clean) clean=1 ;;
        *)       forward+=("$arg") ;;
    esac
done

if ((clean)); then
    if ((${#forward[@]})); then
        echo "[build] --clean 只做清理，其余参数一并忽略：${forward[*]}" >&2
    fi
    echo '[build] --clean：删除 build/ 和 install/' >&2
    rm -rf -- "$root/build" "$root/install"
    echo '[build] 清理完成。要编译就再执行一次 ./scripts/build.sh' >&2
    exit 0
fi

cd "$root"
source /opt/ros/humble/setup.bash

# 把根目录的启停入口和它依赖的 lib 一并放进 install/scripts/：
# 编译产物和启动方式绑在一起，部署时只搬 install/ 一个目录就够了。
# 各包自己的脚本由各自的 scripts/build.sh 调 install_package_scripts 复制。
sync_root_scripts() {
    local dst="$root/install/scripts"
    mkdir -p "$dst/lib"
    cp -f "$root/scripts/run.sh" "$root/scripts/kill.sh" "$dst/"
    chmod 755 "$dst/run.sh" "$dst/kill.sh"
    cp -f "$root/scripts/lib/paths.sh" "$root/scripts/lib/node.sh" \
          "$root/scripts/lib/venv.sh" "$dst/lib/"
    chmod 644 "$dst/lib/"*.sh
    echo '[build] 启停入口 -> install/scripts'
}

sync_root_scripts

# 让 colcon 根据 package.xml 决定顺序，逐包执行各自的构建入口。
packages=$(colcon list --base-paths src --topological-order --paths-only)
if [[ -z "$packages" ]]; then
    echo 'src/ 下没有找到 ROS 2 包。' >&2
    exit 1
fi
while IFS= read -r package_dir; do
    MOS550W_ORDERED_BUILD=1 "$package_dir/scripts/build.sh" ${forward[@]+"${forward[@]}"} </dev/null
done <<< "$packages"
