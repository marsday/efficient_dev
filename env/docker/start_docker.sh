#!/usr/bin/env bash
set -eo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# 构建在 source 这一刻触发; build_docker.sh 解析参数后会把 -r 的结果写入
# 全局 IMAGE_ENV(dev/rel), 这里据此决定容器名与镜像名
source "${TOP_DIR}/docker/build_docker.sh" "$@"

# -h: build_docker.sh 已输出帮助, 这里直接退出, 不建容器
if [ "${HELP_SHOWN}" = "true" ]; then
  exit 0
fi

# 发布包可能经由目录软链接启动；以真实目录创建挂载并比较复用条件。
if [ "${IMAGE_ENV}" = "rel" ]; then
  TOP_DIR="$(cd "${TOP_DIR}" && pwd -P)"
fi

CONTAINER="$(whoami)_grimlock_${IMAGE_ENV}"
IMAGE="$(latest_image)"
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
      bash /HomeInDocker/docker/create_container_user.sh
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
    local current_image recreate="false"
    current_image="$(docker inspect -f '{{.Config.Image}}' "${container}")"
    if [ "${current_image}" != "${image}" ]; then
      recreate="true"
    fi
    if [ "${IMAGE_ENV}" = "rel" ]; then
      local current_id expected_id current_mount
      current_id="$(docker inspect -f '{{.Image}}' "${container}")"
      expected_id="$(docker image inspect -f '{{.Id}}' "${image}")"
      current_mount="$(docker inspect -f '{{range .Mounts}}{{if and (eq .Type "bind") (or (eq .Destination "/HomeInDocker") (eq .Destination "/HomeInDocker/"))}}{{.Source}}{{end}}{{end}}' "${container}")"
      # 缺少绑定目录或旧目录已移除时也必须重建，不能继续使用旧发布包。
      if [ -n "${current_mount}" ]; then
        current_mount="$(cd "${current_mount}" 2>/dev/null && pwd -P)" || current_mount=""
      fi
      if [ "${current_id}" != "${expected_id}" ] || [ "${current_mount}" != "${TOP_DIR}" ]; then
        recreate="true"
      fi
    fi
    if [ "${recreate}" = "true" ]; then
      echo "[start_docker] 容器 ${container} 的镜像或发布包挂载与当前要求不一致，重建容器..."
      docker rm -f "${container}"
      start_container_with_user
    else
      if [ -z "$(docker ps -q -f "name=^/${container}$")" ]; then
        echo "[start_docker] 容器 ${container} 已存在但未运行，开始启动..."
        docker start "${container}"
      else
        echo "[start_docker] 容器 ${container} 已在运行。"
      fi
    fi
  fi

# 不进入容器, 创建完容器直接退出 GRIMLOCK_NO_ENTER=true ./docker/start_docker.sh
  if [ "${GRIMLOCK_NO_ENTER:-false}" != "true" ]; then
    enter_container_as_user
  fi
}

main
