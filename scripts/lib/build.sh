#!/usr/bin/env bash
# 由各包的 scripts/build.sh 加载。独立构建时一并构建工作区内的依赖。
build_package() {
    local package="$1" selection=--packages-up-to arch arm arg
    shift
    cd "$(dirname "${BASH_SOURCE[0]}")/../.."
    source /opt/ros/humble/setup.bash
    if [[ ${GRIMLOCK_ORDERED_BUILD:-0} == 1 ]]; then
        selection=--packages-select
    fi

    arch=$(uname -m)
    case "$arch" in
        aarch64*|arm*) arm=ON ;;
        *)             arm=OFF ;;
    esac
    echo "[build] $package ($arch, GRIMLOCK_ARM=$arm)"
    # colcon 只保留最后一组 --cmake-args，已有参数时合并到同一组。
    local args=() cmake_args=(--cmake-args "-DGRIMLOCK_ARM:BOOL=$arm")
    for arg in "$@"; do
        if [[ $arg == --cmake-args ]]; then
            args+=("${cmake_args[@]}")
            cmake_args=()
        else
            args+=("$arg")
        fi
    done
    "${BUILD_PYTHON:-/usr/bin/python3}" /usr/bin/colcon build \
        --base-paths src "$selection" "$package" "${args[@]}" "${cmake_args[@]}"
}
