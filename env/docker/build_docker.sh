#!/bin/bash
set -eo pipefail

# 脚本所在目录, 所有 dockerfile 都放在这里
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

IMAGE_BASE="grimlock_ros2_dev"
IMAGE_VERSIONS=()

# -h 请求: 由 main() 解析 -h 后置为 true, 调用方(如 start_docker.sh)据此跳过后续流程
HELP_SHOWN="false"

# 只扫描脚本同目录，保留文件名中的原始版本号作为镜像标签。
discover_image_versions() {
    local file version sorted
    local candidates=()
    for file in "${SCRIPT_DIR}"/dockerfile_*; do
        [[ -f "${file}" ]] || continue
        version="${file##*/dockerfile_}"
        [[ ${version} =~ ^[0-9]+\.[0-9]+$ ]] || continue
        candidates+=("${version}")
    done

    if [ "${#candidates[@]}" -eq 0 ]; then
        echo "[build_docker] ${SCRIPT_DIR} 下未找到 dockerfile_<数字.数字> 文件。" >&2
        return 1
    fi

    # 固定小数点为 .，按十进制数值排序。去重后数量减少说明存在等值版本。
    sorted="$(printf '%s\n' "${candidates[@]}" | LC_ALL=C sort -nu)" || return 1
    IMAGE_VERSIONS=()
    while IFS= read -r version; do
        IMAGE_VERSIONS+=("${version}")
    done <<< "${sorted}"
    if [ "${#IMAGE_VERSIONS[@]}" -ne "${#candidates[@]}" ]; then
        echo "[build_docker] 存在数值重复的版本（如 0.1 和 0.10），请检查：${candidates[*]}" >&2
        return 1
    fi

    # start_docker.sh 使用数值最大的版本。
    IMAGE_VERSION="${IMAGE_VERSIONS[${#IMAGE_VERSIONS[@]} - 1]}"
}

# ============================ 镜像构建 ============================
# 基础镜像仍按版本复用，后续镜像由 Docker 根据 COPY 的清单决定是否重建。
# 参数: <镜像名> <dockerfile 文件名> <use_cn_mirror> [父镜像名]
build_image() {
    local image="$1"
    local dockerfile="$2"
    local use_cn_mirror="$3"
    local parent_image="${4:-}"

    if [ -z "${parent_image}" ] && docker image inspect "${image}" >/dev/null 2>&1; then
        return 0
    fi

    local context="${SCRIPT_DIR}"
    local build_args=()
    if [ -n "${parent_image}" ]; then
        # dockerfile_0.02 从 env/deps/ 读取 Docker 和原生部署共用的清单。
        context="${SCRIPT_DIR}/.."
        build_args+=(--build-arg "PARENT_IMAGE=${parent_image}")
    else
        build_args+=(--build-arg "USE_CN_MIRROR=${use_cn_mirror}")
        if [ "${use_cn_mirror}" = "true" ]; then
            local base_image="${GRIMLOCK_CN_BASE_IMAGE:-m.daocloud.io/docker.io/library/ubuntu:22.04}"
            build_args+=(--build-arg "BASE_IMAGE=${base_image}")
            echo "Using base image ${base_image}"
        fi
    fi

    echo "Building Docker image ${image}..."
    docker build "${build_args[@]}" -f "${SCRIPT_DIR}/${dockerfile}" -t "${image}" "${context}"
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

    # 全部构建成功后再更新 latest，避免继续指向旧版本。
    docker tag "${image}" "${IMAGE_BASE}:latest" || return $?

    echo "Docker images built successfully."
    echo "Current image: ${image}"
}

# 使用帮助
usage() {
    cat <<'EOF'
用法: build_docker.sh [-c] [-h]

自动扫描同目录的 dockerfile_<数字.数字>，按十进制数值从小到大构建。

  -c        通过 DaoCloud 拉取 Ubuntu 基础镜像，Ubuntu apt、ROS 和 pip 使用清华源
            可用 GRIMLOCK_CN_BASE_IMAGE 指定完整的国内基础镜像名（含标签）
            不带 -c 时使用 Dockerfile 默认基础镜像和官方源
  -h        显示本帮助并退出
EOF
}

main() {
    # -c 仅在构建基础镜像时生效，后续镜像继承该层配置。
    local use_cn_mirror="false"
    local opt

    while getopts "ch" opt; do
        case "${opt}" in
            c) use_cn_mirror="true" ;;
            h) usage; HELP_SHOWN="true"; return 0 ;;
            *) usage >&2; return 2 ;;
        esac
    done

    discover_image_versions || return 1
    echo "[build_docker] 构建顺序：${IMAGE_VERSIONS[*]}"
    build_images "${use_cn_mirror}"
}

main "$@"
