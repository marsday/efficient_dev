#!/usr/bin/env bash
# 由各包的 scripts/build.sh 加载。独立构建时一并构建工作区内的依赖。
#
# 本层认识的选项，会在传给 colcon 之前摘掉：
#   -a, --arm[=ON|OFF]   强制 MOS550W_ARM，默认按 uname -m 判断（aarch64 为 ON）
#   -r, --release        按 RelWithDebInfo 编（-O2 带 -g，发布用但仍能调试）
#   -d, --debug          按 Debug 编（不写 -r 时就是它）
# 其余参数原样交给 colcon，例如 --cmake-args -DXXX=1
#
# 本文件会被 build 复制到 install/scripts/lib/，那里的副本不要直接改。

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/paths.sh"

# 把本包要随产物发布的脚本复制到 install/<包>/scripts/。
# 由各包自己的 scripts/build.sh 在 build_package 之后调用，列出来的就是跟着产物走的：
#
#   install_package_scripts mos550_publisher run.sh kill.sh
#
# 以后这个包多一个 run2.sh，在这里加个名字就行。之前发布过、这次不再列出的副本会被删掉；
# 一个都不列就清空这个目录（纯库包本来就不用调）。
install_package_scripts() {
    local package=$1
    shift
    local root=${MOS550W_ROOT:-}
    if [[ -z $root ]]; then
        root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P) || return 1
    fi

    local src="$root/src/$package/scripts" dst="$root/install/$package/scripts"
    local name f keep=()

    for name in "$@"; do
        if [[ -f $src/$name ]]; then
            keep+=("$name")
        else
            echo "[build] src/$package/scripts/$name 不存在，跳过" >&2
        fi
    done

    if ((${#keep[@]} == 0)); then
        [[ -d $dst ]] && rm -rf -- "$dst"
        return 0
    fi

    mkdir -p "$dst"
    for name in "${keep[@]}"; do
        cp -f "$src/$name" "$dst/$name"
        chmod 755 "$dst/$name"
    done

    # 清掉以前发布过、这次不再列出的
    for f in "$dst"/*; do
        [[ -e $f ]] || continue
        name=${f##*/}
        if [[ " ${keep[*]} " != *" $name "* ]]; then
            rm -f -- "$f"
        fi
    done

    echo "[build] $package 的脚本 -> install/$package/scripts：${keep[*]}"
}

build_package() {
    local package="$1" selection=--packages-up-to arch arg
    local build_type=Debug want_arm="" arm_note=""
    local keep=()
    shift

    for arg in "$@"; do
        case $arg in
            -r | --release) build_type=RelWithDebInfo ;;
            -d | --debug)   build_type=Debug ;;
            -a | --arm)     want_arm=ON ;;
            --arm=*)        want_arm=${arg#--arm=} ;;
            *)              keep+=("$arg") ;;
        esac
    done

    local root
    root=$(resolve_ws_root "$(dirname "${BASH_SOURCE[0]}")") || {
        echo '[build] 找不到工作区根' >&2
        return 1
    }
    cd "$root"
    # 供后面的 install_package_scripts 用，避免它再算一次根
    MOS550W_ROOT=$root
    source /opt/ros/humble/setup.bash
    if [[ ${MOS550W_ORDERED_BUILD:-0} == 1 ]]; then
        selection=--packages-select
    fi

    arch=$(uname -m)
    if [[ -n $want_arm ]]; then
        arm=$want_arm
        arm_note=" 指定"
    else
        case "$arch" in
            aarch64*|arm*) arm=ON ;;
            *)             arm=OFF ;;
        esac
    fi
    echo "[build] $package ($arch, MOS550W_ARM=$arm$arm_note, CMAKE_BUILD_TYPE=$build_type)"

    # colcon 只保留最后一组 --cmake-args，已有参数时合并到同一组。
    local args=() cmake_args=(--cmake-args
                              "-DMOS550W_ARM:BOOL=$arm"
                              "-DCMAKE_BUILD_TYPE:STRING=$build_type")
    for arg in ${keep[@]+"${keep[@]}"}; do
        if [[ $arg == --cmake-args ]]; then
            args+=("${cmake_args[@]}")
            cmake_args=()
        else
            args+=("$arg")
        fi
    done
    "${BUILD_PYTHON:-/usr/bin/python3}" /usr/bin/colcon build \
        --base-paths src "$selection" "$package" "${args[@]}" \
        ${cmake_args[@]+"${cmake_args[@]}"}
}
