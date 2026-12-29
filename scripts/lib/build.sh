#!/usr/bin/env bash
# 由各包的 scripts/build.sh 加载。独立构建时一并构建工作区内的依赖。
#
# 本层认识的选项，会在传给 colcon 之前摘掉：
#   -a, --arm[=ON|OFF]   强制 MOS550W_ARM，默认按 uname -m 判断（aarch64 为 ON）
#   -r, --release        按 RelWithDebInfo 编（-O2 带 -g，发布用但仍能调试）
#   -d, --debug          按 Debug 编（不写 -r 时就是它）
# 其余参数原样交给 colcon，例如 --cmake-args -DXXX=1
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

    cd "$(dirname "${BASH_SOURCE[0]}")/../.."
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
