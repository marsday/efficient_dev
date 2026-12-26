#!/bin/bash
set -eo pipefail

# 脚本所在目录, 所有 dockerfile 都放在这里
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 开发镜像版本链由低到高，每版对应同目录的 dockerfile_<版本>
IMAGE_BASE="grimlock_ros2_dev"
IMAGE_VERSIONS=(0.01)

# -h 请求: 由 main() 解析 -h 后置为 true, 调用方(如 start_docker.sh)据此跳过后续流程
HELP_SHOWN="false"

# 供 start_docker.sh 创建或复用开发容器时使用
latest_image() {
    echo "${IMAGE_BASE}:latest"
}

# ============================ 镜像构建 ============================
# 构建单个镜像, 已存在则跳过(改过 dockerfile 后需先 docker rmi 对应版本)
# 参数: <镜像名> <dockerfile 文件名> <use_cn_mirror> [父镜像名]
build_image() {
    local image="$1"
    local dockerfile="$2"
    local use_cn_mirror="$3"
    local parent_image="${4:-}"

    if docker image inspect "${image}" >/dev/null 2>&1; then
        return 0
    fi

    local build_args=(--build-arg "USE_CN_MIRROR=${use_cn_mirror}")
    if [ -n "${parent_image}" ]; then
        build_args+=(--build-arg "PARENT_IMAGE=${parent_image}")
    elif [ "${use_cn_mirror}" = "true" ]; then
        # 仅在版本链首层覆盖基础镜像，后续层继续使用本地父镜像。
        local base_image="${GRIMLOCK_CN_BASE_IMAGE:-m.daocloud.io/docker.io/library/ubuntu:24.04}"
        build_args+=(--build-arg "BASE_IMAGE=${base_image}")
        echo "Using base image ${base_image}"
    fi

    echo "Building Docker image ${image} (USE_CN_MIRROR=${use_cn_mirror})..."
    docker build "${build_args[@]}" -f "${SCRIPT_DIR}/${dockerfile}" -t "${image}" "${SCRIPT_DIR}"
}

# 按版本链依次构建，每一版以上一版为父镜像
build_images() {
    local use_cn_mirror="$1"
    local version image parent_image=""
    for version in "${IMAGE_VERSIONS[@]}"; do
        image="${IMAGE_BASE}:${version}"
        build_image "${image}" "dockerfile_${version}" "${use_cn_mirror}" "${parent_image}" || return $?
        parent_image="${image}"
    done

    # 仅在缺少 latest 时为版本链的最后一个镜像补别名
    local latest_alias
    latest_alias="$(latest_image)"
    if ! docker image inspect "${latest_alias}" >/dev/null 2>&1; then
        echo "Tagging ${image} -> ${latest_alias}..."
        docker tag "${image}" "${latest_alias}" || return $?
    fi

    echo "Docker images built successfully."
    echo "Current image: ${image}"
}

# 使用帮助
usage() {
    cat <<'EOF'
用法: build_docker.sh [-c] [-h]

使用同目录的 dockerfile_<版本> 构建开发镜像 grimlock_ros2_dev。

  -c        通过 DaoCloud 拉取 Ubuntu 基础镜像，Ubuntu apt、ROS 和 pip 使用清华源
            可用 GRIMLOCK_CN_BASE_IMAGE 指定完整的国内基础镜像名（含标签）
            不带 -c 时使用 Dockerfile 默认基础镜像和官方源
  -h        显示本帮助并退出
EOF
}

main() {
    # -c 仅在需要构建镜像时生效；已有版本镜像不重新构建
    local use_cn_mirror="false"
    local opt

    while getopts "ch" opt; do
        case "${opt}" in
            c) use_cn_mirror="true" ;;
            h) usage; HELP_SHOWN="true"; return 0 ;;
            *) usage >&2; return 2 ;;
        esac
    done

    build_images "${use_cn_mirror}"
}

main "$@"
