#!/usr/bin/env bash
# 每个包的每个可执行程序各管一个节点实例：
#   PID、锁、日志三样都按 "<包名>.<可执行名>" 命名，
#   同一个包里放多个节点，不会互相覆盖状态，也不会互相挡着起不来。
#
# 本文件会被 build 复制到 install/scripts/lib/，那里的副本不要直接改。

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/paths.sh"

# 工作区根：脚本在源码树里就是仓库根，在部署目录里就是 $HOME/moss550w。
# MOS550W_WORKSPACE 可以强制指定，留作特殊场景的兜底。
workspace=${MOS550W_WORKSPACE:-$(resolve_ws_root "$(dirname "${BASH_SOURCE[0]}")")}
# PID 和锁按用户、工作区隔离，同一个工作区换个路径也不会跟旧的串。
state_dir="$HOME/.ros/moss550w/$(printf '%s' "$workspace" | cksum | cut -d' ' -f1)"

# 加锁：同一个 <包>.<可执行> 的启停操作排队执行。
# 注意 exec 9> 打开的 fd 会一直留在当前 shell 里，所以下面几个函数体都写在
# 子 shell 里（func() ( ... )），函数返回时 fd 关掉、锁自动释放。
lock_node() {
    local package=$1 executable=${2:-}
    mkdir -p "$state_dir"
    pid_file="$state_dir/$package.$executable.pid"
    exec 9>"$state_dir/$package.$executable.lock"
    flock 9
}

# 拼出 install 里某个可执行文件的路径，两种安装布局都支持
node_entry() {
    local package=$1 executable=$2 prefix="$workspace/install"
    if ! grep -qx merged "$prefix/.colcon_install_layout" 2>/dev/null; then
        prefix+="/$package"
    fi
    printf '%s\n' "$prefix/lib/$package/$executable"
}

# 判断 PID 文件里记的进程，是不是"现在要管的这个入口"。四个条件同时成立才算：
#   1. PID 是个数字，且 /proc/<pid> 还在（进程活着）
#   2. 记下的入口路径就是这次要查的那个可执行文件（不是同包里的别的节点）
#   3. 进程启动时间和记下的一致（防止 PID 被系统回收后重新分配给别的程序）
#   4. 进程命令行里确实有这条入口路径
# 缺任何一条都当作"不在运行"，宁可多起一个，也不误杀别人的进程。
node_running() {
    local started saved_entry
    [[ -n $entry && -f $pid_file ]] || return 1
    read -r pid started saved_entry < "$pid_file" || return 1
    [[ $pid =~ ^[0-9]+$ && -r /proc/$pid/stat ]] || return 1
    [[ $saved_entry == "$entry" ]] || return 1
    [[ $(awk '{print $22}' "/proc/$pid/stat" 2>/dev/null) == "$started" ]] || return 1
    grep -Fzxq -- "$entry" "/proc/$pid/cmdline" 2>/dev/null
}

# 启动 <包>/<可执行>。其余参数是前缀命令，例如 python 节点传 "$venv/bin/python"。
# 已经在跑就直接返回 0，不重复启动。
start_node() (
    local package=$1 executable=$2
    shift 2
    [[ -n $executable ]] || { echo '[run] 需要给出可执行程序名' >&2; return 2; }

    lock_node "$package" "$executable"
    entry=$(node_entry "$package" "$executable")
    if node_running; then
        echo "[run] $package/$executable 已在运行 (PID $pid)" >&2
        return 0
    fi
    if [[ ! -x $entry ]]; then
        echo "[run] 未找到 $entry，请先执行 scripts/build.sh。" >&2
        return 1
    fi

    source "$workspace/install/setup.bash"
    local log="$workspace/log/nodes/$package.$executable.log"
    mkdir -p "${log%/*}"
    # 直接运行安装产物，不经 ros2 run，记下的 PID 就是节点自己的。
    # setsid：脱离当前终端，关掉终端不会把节点带走。
    # 9>&-：别把锁的 fd 漏给子进程，否则锁会一直被占着，后续启停全卡住。
    setsid "$@" "$entry" </dev/null >"$log" 2>&1 9>&- &
    pid=$!
    local started
    started=$(awk '{print $22}' "/proc/$pid/stat" 2>/dev/null) || started=''
    echo "$pid $started $entry" > "$pid_file"

    # 起来之后等一下再看一眼，程序自己启动失败（比如 import 报错）能当场发现
    sleep 0.5
    if ! node_running; then
        rm -f "$pid_file"
        echo "[run] $package/$executable 启动失败，请检查 $log" >&2
        tail -n 15 "$log" >&2
        return 1
    fi

    echo "[run] $package/$executable (PID $pid) -> $log" >&2
    # 只有真正新起的节点才输出 PID，调用方据此判断是"新起"还是"本来就在跑"
    echo "$pid"
)

# 停止 <包>/<可执行>。第三个参数给 PID 时只停那一个实例，避免误停别人后来起的。
stop_node() (
    local package=$1 executable=${2:-} expected_pid=${3:-}
    [[ -n $executable ]] || { echo '[kill] 需要给出可执行程序名' >&2; return 2; }

    lock_node "$package" "$executable"
    entry=$(node_entry "$package" "$executable")
    local name="$package/$executable"

    if ! node_running; then
        rm -f "$pid_file"
        echo "[kill] $name 未运行"
        return 0
    fi
    if [[ -n $expected_pid && $expected_pid != "$pid" ]]; then
        echo "[kill] $name 的 PID 已经不是 $expected_pid 了（现在是 $pid），跳过"
        return 0
    fi

    # 先礼后兵：发 SIGTERM 让它自己退，不强杀，避免打断正在写的文件
    kill -TERM "$pid"
    local i
    for ((i = 0; i < 50; i++)); do
        if ! node_running; then
            rm -f "$pid_file"
            echo "[kill] $name 已停止"
            return 0
        fi
        sleep 0.1
    done

    echo "[kill] $name (PID $pid) 5 秒内没退出，保留 PID 记录，可以再执行一次 kill。" >&2
    return 1
)
