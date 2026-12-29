#!/usr/bin/env bash
# 每个包管理一个节点。PID 和锁按用户、工作区隔离，日志留在工作区。
workspace=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
state_dir="$HOME/.ros/moss550w/$(printf '%s' "$workspace" | cksum | cut -d' ' -f1)"

lock_node() {
    mkdir -p "$state_dir"
    pid_file="$state_dir/$1.pid"
    exec 9>"$state_dir/$1.lock"
    flock 9
}

# 同时校验 Linux 启动时间和入口路径，避免 PID 被复用后误杀其他进程。
node_running() {
    local started
    [[ -f $pid_file ]] && read -r pid started entry < "$pid_file" &&
        [[ $pid =~ ^[0-9]+$ && -r /proc/$pid/stat ]] &&
        [[ $entry == "$workspace/install/"*"lib/$package/"* ]] &&
        [[ $(awk '{print $22}' "/proc/$pid/stat" 2>/dev/null) == "$started" ]] &&
        grep -Fzxq -- "$entry" "/proc/$pid/cmdline" 2>/dev/null
}

start_node() {
    local package=$1 executable=$2
    shift 2
    lock_node "$package"
    if node_running; then
        echo "[run] $package 已在运行 (PID $pid)" >&2
        return 0
    fi

    local prefix="$workspace/install"
    if ! grep -qx merged "$prefix/.colcon_install_layout" 2>/dev/null; then
        prefix+="/$package"
    fi
    entry="$prefix/lib/$package/$executable"
    if [[ ! -x $entry ]]; then
        echo "[run] 未找到 $entry，请先执行 scripts/build.sh。" >&2
        return 1
    fi
    source "$workspace/install/setup.bash"
    local log="$workspace/log/nodes/$package.log"
    mkdir -p "${log%/*}"
    # 直接运行安装产物，避免记录到 ros2 run 的父进程。关闭子进程继承的锁。
    setsid "$@" "$entry" </dev/null >"$log" 2>&1 9>&- &
    pid=$!
    local started
    started=$(awk '{print $22}' "/proc/$pid/stat" 2>/dev/null) || started=''
    echo "$pid $started $entry" > "$pid_file"
    sleep 0.5
    if ! node_running; then
        rm -f "$pid_file"
        echo "[run] $package 启动失败，请检查 $log" >&2
        tail -n 15 "$log" >&2
        return 1
    fi
    echo "[run] $package (PID $pid) -> $log" >&2
    # 仅新启动的节点返回 PID，供总入口启动失败时回滚。
    echo "$pid"
}

stop_node() {
    local package=$1 expected_pid=${2:-}
    lock_node "$package"
    if ! node_running; then
        rm -f "$pid_file"
        echo "[kill] $package 未运行"
        return 0
    fi
    if [[ -n $expected_pid && $expected_pid != "$pid" ]]; then
        return 0
    fi
    kill -TERM "$pid"
    for ((i=0; i<50; i++)); do
        if ! node_running; then
            rm -f "$pid_file"
            echo "[kill] $package 已停止"
            return 0
        fi
        sleep 0.1
    done
    echo "[kill] $package (PID $pid) 仍在运行，保留 PID 记录。" >&2
    return 1
}
