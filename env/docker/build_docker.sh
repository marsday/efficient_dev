#!/bin/bash
set -eo pipefail

# 脚本所在目录, 所有 dockerfile 都放在这里
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# 开发镜像版本链, 由低到高; 每版对应同目录 dockerfile_<版本>
IMAGE_VERSIONS=(0.01)
# 运行镜像版本链, 由低到高; 每版对应同目录 rel_dockerfile_<版本>
REL_IMAGE_VERSIONS=(0.01 0.02)

# ============================ 镜像命名 ============================
# 当前镜像环境: dev=开发镜像, rel=发布镜像
# 由 main() 解析 -r 后设置, 默认开发环境; 镜像名与容器名都用它:
IMAGE_ENV="dev"

# -h 请求: 由 main() 解析 -h 后置为 true, 调用方(如 start_docker.sh)据此跳过后续流程
HELP_SHOWN="false"

# 镜像基名, 开发与发布用不同基名, 互不覆盖:
image_basename() {
    case "${IMAGE_ENV}" in
        rel) echo "grimlock_ros2_rel" ;;
        *)   echo "grimlock_ros2_dev" ;;
    esac
}

# 当前环境的最新镜像标签, 供 start_docker.sh 创建/复用容器时使用
latest_image() {
    echo "$(image_basename):latest"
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

# 按版本链依次构建, 每一版以上一版为父镜像, 并为最后一版补 latest 别名
# 参数: <镜像基名> <dockerfile 前缀> <use_cn_mirror> <版本, 由低到高>
build_images() {
    local image_base="$1"
    local dockerfile_prefix="$2"
    local use_cn_mirror="$3"
    shift 3
    local versions=("$@")

    local version image parent_image=""
    for version in "${versions[@]}"; do
        image="${image_base}:${version}"
        build_image "${image}" "${dockerfile_prefix}_${version}" "${use_cn_mirror}" "${parent_image}" || return $?
        parent_image="${image}"
    done

    # 发布环境的 latest 必须指向当前版本链末版，避免升级后仍复用旧别名。
    # 开发环境保留既有行为：仅在缺少 latest 时补别名。
    local latest_image="${image_base}:${versions[${#versions[@]} - 1]}"
    local latest_alias="${image_base}:latest"
    if [ "${IMAGE_ENV}" = "rel" ]; then
        local target_id alias_id
        target_id="$(docker image inspect -f '{{.Id}}' "${latest_image}")" || return $?
        alias_id="$(docker image inspect -f '{{.Id}}' "${latest_alias}" 2>/dev/null)" || alias_id=""
        if [ "${alias_id}" != "${target_id}" ]; then
            echo "Tagging ${latest_image} -> ${latest_alias}..."
            docker tag "${latest_image}" "${latest_alias}" || return $?
        fi
    elif ! docker image inspect "${latest_alias}" >/dev/null 2>&1; then
        echo "Tagging ${latest_image} -> ${latest_alias}..."
        docker tag "${latest_image}" "${latest_alias}" || return $?
    fi
}

# 使用帮助
usage() {
    cat <<'EOF'
用法: build_docker.sh [-r] [-c] [-h]

  不传 -r   构建开发镜像 grimlock_ros2_dev, 使用 docker/dockerfile_<版本>
  -r        构建发布镜像 grimlock_ros2_rel, 使用 docker/rel_dockerfile_<版本>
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

    while getopts "rch" opt; do
        case "${opt}" in
            r) IMAGE_ENV="rel" ;;
            c) use_cn_mirror="true" ;;
            h) usage; HELP_SHOWN="true"; return 0 ;;
            *) usage >&2; return 2 ;;
        esac
    done

    # 开发链版本取顶层 IMAGE_VERSIONS(CI 也解析它), 发布链取 REL_IMAGE_VERSIONS
    local dockerfile_prefix="dockerfile"
    local versions=("${IMAGE_VERSIONS[@]}")
    if [ "${IMAGE_ENV}" = "rel" ]; then
        dockerfile_prefix="rel_dockerfile"
        versions=("${REL_IMAGE_VERSIONS[@]}")
    fi

    local image_base
    image_base="$(image_basename)"

    build_images "${image_base}" "${dockerfile_prefix}" "${use_cn_mirror}" "${versions[@]}" || return $?

    echo "Docker images built successfully."
    echo "Current image: ${image_base}:${versions[${#versions[@]} - 1]}"
}

main "$@"
