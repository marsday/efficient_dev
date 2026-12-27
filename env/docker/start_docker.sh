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
CONTAINER="$(whoami)_grimlock_dev_${IMAGE_VERSION}_ws"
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
    --network "${GRIMLOCK_NETWORK:-host}" \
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
    local current_id expected_id mounted_dir
    mounted_dir="$(docker inspect -f '{{range .Mounts}}{{if eq .Destination "/HomeInDocker"}}{{.Source}}{{end}}{{end}}' "${container}")"
    if [ "${mounted_dir}" != "${TOP_DIR}" ]; then
      echo "[start_docker] ${container} 挂载的是 ${mounted_dir}，当前仓库为 ${TOP_DIR}。请先给旧容器改名。" >&2
      return 1
    fi
    current_id="$(docker inspect -f '{{.Image}}' "${container}")"
    expected_id="$(docker image inspect -f '{{.Id}}' "${image}")"
    if [ "${current_id}" != "${expected_id}" ]; then
      echo "[start_docker] ${image} 已更新，保留旧容器 ${container}。请先将其改名再重新运行，例如：" >&2
      echo "docker rename ${container} ${container}_backup" >&2
      return 1
    elif [ -z "$(docker ps -q -f "name=^/${container}$")" ]; then
      echo "[start_docker] 容器 ${container} 已存在但未运行，开始启动..."
      docker start "${container}"
    else
      echo "[start_docker] 容器 ${container} 已在运行。"
    fi
  fi

  # 只启动容器时使用 GRIMLOCK_NO_ENTER=true ./env/docker/start_docker.sh
  if [ "${GRIMLOCK_NO_ENTER:-false}" != "true" ]; then
    enter_container_as_user
  fi
}

main
