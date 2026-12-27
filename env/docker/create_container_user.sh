#!/usr/bin/env bash
# ============================ 容器内侧入口 ============================
# 宿主机建好容器后以 root 触发:
#   docker exec -u root <容器> bash /HomeInDocker/env/docker/create_container_user.sh
set -eo pipefail
# SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# TOP_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

create_container_user() {
  local user_name="${DOCKER_USER:-$USER}"
  local uid="${DOCKER_USER_ID:-$(id -u)}"
  local group_name="${DOCKER_GRP:-$user_name}"
  local gid="${DOCKER_GRP_ID:-${uid}}"

  if grep -q "^${user_name}:" /etc/passwd; then
    echo "[docker_user_mapping] User '${user_name}' already exists, skip."
    _grant_extra_groups "${user_name}"
    return 0
  fi

  _create_user_account "${user_name}" "${uid}" "${group_name}" "${gid}"
  _setup_user_home "${user_name}" "${uid}" "${gid}"
  _grant_extra_groups "${user_name}"
  echo "[docker_user_mapping] User '${user_name}' (uid=${uid}, gid=${gid}) created."
}

_create_user_account() {
  local user_name="$1"; local uid="$2"
  local group_name="$3"; local gid="$4"

  # 组处理：同名存在则跳过；GID 被占用则改名复用；否则新建
  if getent group "${group_name}" >/dev/null; then
    echo "[docker_user_mapping] Group '${group_name}' already exists, skip."
  elif getent group "${gid}" >/dev/null; then
    local old_group
    old_group="$(getent group "${gid}" | cut -d: -f1)"
    groupmod -n "${group_name}" "${old_group}"
    echo "[docker_user_mapping] Renamed group '${old_group}' -> '${group_name}' (gid=${gid})."
  else
    addgroup --gid "${gid}" "${group_name}"
  fi

  # 用户处理：同名存在则跳过；UID 被占用则改名复用；否则新建
  if getent passwd "${user_name}" >/dev/null; then
    echo "[docker_user_mapping] User '${user_name}' already exists, skip."
  elif getent passwd "${uid}" >/dev/null; then
    local old_user
    old_user="$(getent passwd "${uid}" | cut -d: -f1)"
    usermod -l "${user_name}" "${old_user}"
    usermod -d "/home/${user_name}" "${user_name}"
    echo "[docker_user_mapping] Renamed user '${old_user}' -> '${user_name}' (uid=${uid})."
  else
    adduser --disabled-password --force-badname --gecos '' \
      "${user_name}" --uid "${uid}" --gid "${gid}"
  fi

  # 手动补复制 skel 初始化文件
  local user_home
  user_home="$(getent passwd "${user_name}" | cut -d: -f6)"
  mkdir -p "${user_home}"
  if [[ -d /etc/skel ]]; then
    cp /etc/skel/.* "${user_home}/" 2>/dev/null || true
  fi
  chown -R "${uid}:${gid}" "${user_home}" 2>/dev/null || true
}

_setup_user_home() {
  local user_name="$1"; local uid="$2"; local gid="$3"
  local user_home
  user_home="$(getent passwd "${user_name}" | cut -d: -f6)"

  # 将 ROS2 环境 source 追加到用户 .bashrc（幂等，避免重复添加）
  local bashrc="${user_home}/.bashrc"
  touch "${bashrc}"
  if ! grep -Fxq 'source /opt/ros/humble/setup.bash' "${bashrc}"; then
    echo 'source /opt/ros/humble/setup.bash' >> "${bashrc}"
  fi

#  if ! grep -q 'source /HomeInDocker/install/setup.bash' "${bashrc}"; then
#    echo 'source /HomeInDocker/install/setup.bash' >> "${bashrc}"
#  fi

  # Jammy 的 Bash 会将 .* 展开到上级目录，只调整本次写入的文件。
  chown "${uid}:${gid}" "${bashrc}"
}

_grant_extra_groups() {
  local user_name="$1"

  usermod -aG sudo "${user_name}" 2>/dev/null || true
  usermod -aG video "${user_name}" 2>/dev/null || true

  # 无密码 sudo（开发容器内，写入 sudoers.d 并设置正确权限）
  if [ -d /etc/sudoers.d ]; then
    echo "${user_name} ALL=(ALL) NOPASSWD:ALL" > "/etc/sudoers.d/${user_name}"
    chmod 440 "/etc/sudoers.d/${user_name}"
  fi

  # 不 chmod 宿主机设备；按设备实际 GID 授权，兼容 ttyUSB/ttyACM 等串口。
  getent group dialout >/dev/null || groupadd --system dialout
  usermod -aG dialout "${user_name}"
  local dev device_gid device_group
  for dev in /dev/ttyS* /dev/ttyUSB* /dev/ttyACM* /dev/ttyAMA* /dev/ttyTHS*; do
    [ -c "${dev}" ] || continue
    device_gid="$(stat -c %g "${dev}")"
    device_group="$(getent group "${device_gid}" | cut -d: -f1)" || true
    if [ -z "${device_group}" ]; then
      device_group="device_${device_gid}"
      groupadd --gid "${device_gid}" "${device_group}"
    fi
    usermod -aG "${device_group}" "${user_name}"
  done

  [ -e /dev/snd ] && usermod -aG audio "${user_name}" 2>/dev/null || true

  if [ -e /dev/kfd ]; then
    getent group render >/dev/null || \
      echo "render:x:$(stat -c %g /dev/kfd):${user_name}" >> /etc/group
    usermod -aG render "${user_name}" 2>/dev/null || true
  fi
}

# if [ "${1:-}" = "create_container_user" ]; then
#   create_container_user
#   exit $?
# fi
create_container_user
