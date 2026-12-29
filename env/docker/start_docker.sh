#!/usr/bin/env bash
set -eo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOP_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd -P)"

# 加载构建脚本时解析参数并构建开发镜像
source "${SCRIPT_DIR}/build_docker.sh" "$@"

# -h: build_docker.sh 已输出帮助, 这里直接退出, 不建容器
if [ "${HELP_SHOWN}" = "true" ]; then
  exit 0
fi

# 工作区容器使用独立的名称，保留旧版仅挂载 env/ 的开发容器。
CONTAINER="$(whoami)_moss550w_dev_${IMAGE_VERSION}"
IMAGE="${IMAGE_BASE}:${IMAGE_VERSION}"
DEV_INSIDE="in-dev-docker"

# 采集当前用户/组信息，输出 "user uid group gid"
collect_host_identity() {
  local user="${CUSTOM_USER-$USER}"
  local uid="${CUSTOM_UID-$(id -u)}"
  local group="${CUSTOM_GROUP-$(id -g -n)}"
  local gid="${CUSTOM_GID-$(id -g)}"
  printf '%s %s %s %s\n' "${user}" "${uid}" "${group}" "${gid}"
}

# 启动容器并完成用户映射
# 参数: <镜像> <容器名> [额外 docker run 参数...]
start_container_with_user() {
  local image="${IMAGE}"
  local container="${CONTAINER}"
  local local_host="$(hostname)"
  local display="${DISPLAY:-:0}"

  read -r user uid group gid <<< "$(collect_host_identity)"

  local gui_args=()
  if [[ -d /tmp/.X11-unix ]]; then gui_args+=(-v /tmp/.X11-unix:/tmp/.X11-unix:ro); fi

  # Linux host 网络共享工控机网口。
  # 开放全部设备并挂载 /dev；非 root 用户仍需设备文件的访问权限。
  # 1. 启动容器（root），注入用户信息环境变量
  docker run -itd \
    --init \
    --privileged \
    -v /dev:/dev \
    --name "${container}" \
    --hostname "${DEV_INSIDE}" \
    -v "${TOP_DIR}:/HomeInDocker/" \
    -e DOCKER_USER="${user}" \
    -e USER="${user}" \
    -e DOCKER_USER_ID="${uid}" \
    -e DOCKER_GRP="${group}" \
    -e DOCKER_GRP_ID="${gid}" \
    -e DISPLAY="${display}" \
    --network "${MOS550W_NETWORK:-host}" \
    --shm-size=512m \
    -e ROS_DOMAIN_ID="${ROS_DOMAIN_ID:-0}" \
    "${gui_args[@]}" \
    --add-host "${DEV_INSIDE}:127.0.0.1" \
    --add-host "${local_host}:127.0.0.1" \
    -e NVIDIA_VISIBLE_DEVICES=all \
    -e NVIDIA_DRIVER_CAPABILITIES=compute,video,graphics,utility \
    "$@" \
    "${image}" sleep infinity

  # 2. 容器启动后，以 root 触发容器内用户创建脚本（非 root 才需要）
  if [[ "${user}" != "root" ]]; then
    docker exec -u root "${container}" \
      bash /HomeInDocker/env/docker/create_container_user.sh
  fi

  # 3. 去掉只在构建期有用的依赖清单。
  #    清单留在镜像里是给后续 dockerfile_0.0x 对照上一版用的，运行时不看它；
  #    容器第一次启动后清掉，之后每次进来 /opt/moss550w 下只有 .venv。
  docker exec -u root "${container}" rm -rf /opt/moss550w/deps
}

# 以映射用户登录容器
enter_container_as_user() {
  local container="${CONTAINER}"
  local user="${CUSTOM_USER-$USER}"
  docker exec -u "${user}" -it "${container}" /bin/bash
}

# 主流程：确保容器存在且运行，最后进入容器
main() {
  local container="${CONTAINER}"
  local image="${IMAGE}"

  if [ -z "$(docker ps -a -q -f "name=^/${container}$")" ]; then
    echo "[start_docker] 容器 ${container} 不存在，开始创建并启动..."
    start_container_with_user
  else
    local mounted_dir image_born container_born image_ts container_ts
    mounted_dir="$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/HomeInDocker"}}{{.Source}}{{end}}{{end}}' "${container}")"
    if [ "${mounted_dir}" != "${TOP_DIR}" ]; then
      echo "[start_docker] ${container} 挂载的是 ${mounted_dir}，当前仓库为 ${TOP_DIR}。请先给旧容器改名。" >&2
      return 1
    fi

    # 不能拿镜像 ID 比较：Docker 29 起默认的 containerd 存储下，
    # 镜像的 .Id 是清单哈希，容器记录的 .Image 是配置哈希，同一份镜像也永远不相等。
    # 改比创建时间：镜像在容器之后重建过才提示；缓存全命中的重建时间不变，不会误报。
    image_born="$(docker image inspect -f '{{.Created}}' "${image}")"
    container_born="$(docker inspect -f '{{.Created}}' "${container}")"
    if image_ts=$(date -d "${image_born}" +%s 2>/dev/null) &&
       container_ts=$(date -d "${container_born}" +%s 2>/dev/null) &&
       (( image_ts > container_ts )); then
      echo "[start_docker] ${image} 比容器新，容器里还是旧环境，本次照常进入。" >&2
      echo "[start_docker] 需要更新时执行：docker rm -f ${container}" >&2
    fi

    if [ -z "$(docker ps -q -f "name=^/${container}$")" ]; then
      echo "[start_docker] 容器 ${container} 已存在但未运行，开始启动..."
      docker start "${container}"
    else
      echo "[start_docker] 容器 ${container} 已在运行。"
    fi
  fi

  # 只启动容器时使用 MOS550W_NO_ENTER=true ./env/docker/start_docker.sh
  if [ "${MOS550W_NO_ENTER:-false}" != "true" ]; then
    enter_container_as_user
  fi
}

main
