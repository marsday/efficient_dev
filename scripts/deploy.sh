#!/usr/bin/env bash
# 部署入口：先检查本机准备情况，再调用 env/ansible 下的 playbook。
#
# 用法（在仓库根目录执行）：
#   ./scripts/deploy.sh                                  完整部署（装系统包 + 部署运行环境）
#   ./scripts/deploy.sh --tags runtime                   只部署运行环境，不问 sudo 密码
#   ./scripts/deploy.sh --tags system                    只装系统包
#   ./scripts/deploy.sh --tags runtime --check --diff    试跑，不改任何东西
#   ./scripts/deploy.sh --target max@192.168.1.100       部署到指定机器，不看 inventory.ini
#
# sudo 密码的来源（只在会跑到 play 1 时才需要），按优先级：
#   1. --sudo-pass <密码>
#   2. --sudo-pass-file <文件>
#   3. 环境变量 MOS_SUDO_PASS_FILE
#   4. 环境变量 MOS_SUDO_PASS
#   5. 有终端时交互询问
#
# 密码不要写进这个文件：它会随 git 历史永久留着，也容易被 CI 的 trace 打印出来。
# --sudo-pass 是给本地手动用的，密码会留在 shell 历史和 ps 输出里；
# 长期跑流水线请用免密 sudo 或 secret 变量（见 env/ansible/README.md）。
#
# 其余参数原样传给 ansible-playbook，所以 --limit、-e、-v 都能直接用。
#
# 这个脚本只留在仓库里，不会被 Ansible 部署到目标机
# （play 2 只复制 run.sh、kill.sh 和 lib/ 下的两个文件）。
set -eo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
repo_root=$(cd "$here/.." && pwd -P)
ansible_dir="$repo_root/env/ansible"

die() { printf '[deploy] %s\n' "$*" >&2; exit 1; }
say() { printf '[deploy] %s\n' "$*"; }

usage() {
    cat <<'EOF'
用法：scripts/deploy.sh [本脚本的选项] [ansible-playbook 的选项]

本脚本自己的选项：
  -h, --help                显示这段说明后退出
  --target [用户@]主机[:端口]
                            直接指定目标机，忽略 env/ansible/inventory.ini
                            只写主机时用 ssh 的默认用户名（一般就是你当前的登录名）
  --sudo-pass <密码>        直接给 sudo 密码（会留在 shell 历史里，本地手动用）
  --sudo-pass-file <文件>   从文件首行读 sudo 密码
                            也可以改用环境变量 MOS_SUDO_PASS / MOS_SUDO_PASS_FILE

其余选项原样交给 ansible-playbook，常用的几个：
  --tags runtime            只部署运行环境（建 venv、同步 install/，启停脚本在 install/ 里），不要 root
  --tags system             只装系统包（要 root）
  --check --diff            试跑，只报会改哪些东西，不动真实文件
  -e key=value              覆盖变量，例如 -e mos_owner=max
  -v / -vv / -vvv           输出越来越详细，排查问题时用
  --list-tasks              只列出会执行哪些任务，不执行

什么时候要 sudo 密码：
  只有 --tags system，或者不指定 --tags（两个 play 都跑）时才需要。
  来源优先级：--sudo-pass > --sudo-pass-file > MOS_SUDO_PASS_FILE > MOS_SUDO_PASS > 终端询问。
  长期跑流水线建议给目标账户配免密 sudo，见 env/ansible/README.md。

关于 --target：
  用 --target 时走 ssh 连接。脚本会先单独验收一次"免密钥登录通没通"，
  没通就直接停下并给出 ssh-copy-id 的命令，不会带着问题继续往下跑。
  要用密码登 ssh 的话先装 sshpass，再加 --ask-pass（这个脚本不认识的参数都会
  原样传给 ansible-playbook），这时会跳过免密钥验收。
  --sudo-pass 给的是目标机上 sudo 的密码，跟 ssh 登录密码是两回事。
  部署本机不要用 --target，直接不带参数跑，走 local 连接更快也不需要 ssh。

例子：
  ./scripts/deploy.sh --sudo-pass '你的密码'          完整部署，本机手动跑
  ./scripts/deploy.sh --tags runtime                  只更新运行环境，不问密码
  ./scripts/deploy.sh --tags runtime --check --diff   先看会改什么，不动手
  ./scripts/deploy.sh --target r1pro@192.168.1.100 --sudo-pass '你的密码'
  ./scripts/deploy.sh --target max@192.168.1.100 --tags runtime

完整说明见 env/ansible/README.md。
EOF
}

# ---------- 解析本脚本自己的参数，其余交给 ansible-playbook ----------
pass_inline=""
pass_file=""
target=""
ansible_args=()
args=("$@")
i=0
while (( i < ${#args[@]} )); do
    case ${args[i]} in
        -h | --help)
            usage
            exit 0
            ;;
        --target)
            target=${args[i + 1]:-}
            [[ -n $target ]] || die "--target 后面要跟目标机，例如 max@192.168.1.100"
            i=$((i + 2))
            ;;
        --target=*)
            target=${args[i]#--target=}
            i=$((i + 1))
            ;;
        --sudo-pass)
            pass_inline=${args[i + 1]:-}
            [[ -n $pass_inline ]] || die "--sudo-pass 后面要跟密码"
            i=$((i + 2))
            ;;
        --sudo-pass=*)
            pass_inline=${args[i]#--sudo-pass=}
            i=$((i + 1))
            ;;
        --sudo-pass-file)
            pass_file=${args[i + 1]:-}
            [[ -n $pass_file ]] || die "--sudo-pass-file 后面要跟文件路径"
            i=$((i + 2))
            ;;
        --sudo-pass-file=*)
            pass_file=${args[i]#--sudo-pass-file=}
            i=$((i + 1))
            ;;
        *)
            ansible_args+=("${args[i]}")
            i=$((i + 1))
            ;;
    esac
done

# ---------- --target 拆成 用户 / 主机 / 端口 ----------
target_user=""
target_host=""
target_port=""
if [[ -n $target ]]; then
    rest=$target
    if [[ $rest == *@* ]]; then
        target_user=${rest%@*}
        rest=${rest##*@}
    fi
    if [[ $rest == *:* ]]; then
        target_port=${rest##*:}
        rest=${rest%:*}
    fi
    target_host=$rest
    [[ -n $target_host ]] || die "--target 里没解析出主机地址：$target"

    # 两边都指定会让 ansible 合并两个清单，出现重名主机时很难看出连的是哪台。
    for a in ${ansible_args[@]+"${ansible_args[@]}"}; do
        case $a in
            -i | --inventory | -i?* | --inventory=*)
                die "给了 --target 就不要再传 $a，两种指定目标机的方式会互相干扰"
                ;;
        esac
    done
fi

# ---------- 临时文件（密码文件、临时清单）跑完就删 ----------
become_args=()
inv_args=()
tmp_pass=""
tmp_inv=""
cleanup() {
    if [[ -n $tmp_pass ]]; then rm -f "$tmp_pass"; fi
    if [[ -n $tmp_inv ]]; then rm -f "$tmp_inv"; fi
}
trap cleanup EXIT

# ---------- ansible 常装在 ~/.local/bin，非登录 shell 里不在 PATH ----------
if ! command -v ansible-playbook >/dev/null 2>&1; then
    for d in "${HOME}/.local/bin" /usr/local/bin; do
        if [[ -x "$d/ansible-playbook" ]]; then
            PATH="$d:$PATH"
            break
        fi
    done
fi

# ---------- 1. 控制机上的工具 ----------
command -v ansible-playbook >/dev/null 2>&1 \
    || die "没有 ansible-playbook。装法：python3 -m pip install --user ansible-core"
say "ansible  $(ansible-playbook --version 2>/dev/null | awk 'NR==1')"

command -v python3 >/dev/null 2>&1 \
    || die "没有 python3，ansible 跑不起来"
say "python3  $(python3 --version 2>&1)"

# rsync 是目标机用的。local 连接时控制机就是目标机，这里检查就够了；
# 连远程 Jetson 时以那边的检查为准（play 2 同步失败会直接报出来）。
command -v rsync >/dev/null 2>&1 \
    || die "没有 rsync。sudo apt-get install -y rsync"
say "rsync    $(rsync --version 2>/dev/null | awk 'NR==1')"

# ---------- 2. 源 install 是否已构建 ----------
# play 2 第一个硬检查就是它，提前报错能少等一轮。
[[ -f "$repo_root/install/setup.bash" ]] \
    || die "install/ 还没构建。先在容器里执行 ./scripts/build.sh"
pkg_count=$(find "$repo_root/install" -maxdepth 1 -mindepth 1 -type d ! -name '.*' ! -name 'scripts' | wc -l)
say "install  已构建（${pkg_count} 个包目录）"

[[ -f "$ansible_dir/deploy_runtime.yml" ]] || die "找不到 $ansible_dir/deploy_runtime.yml"
[[ -f "$ansible_dir/inventory.ini" ]]      || die "找不到 $ansible_dir/inventory.ini"

# ---------- 3. 目标机清单 ----------
# 给了 --target 就完全不用 inventory.ini，现写一份只含这台机器的清单。
# 组名照旧叫 mos_runtime，playbook 里的 hosts 一个字都不用改。
if [[ -n $target_host ]]; then
    tmp_inv=$(mktemp)
    {
        printf '[mos_runtime]\n'
        printf 'mos_target ansible_host=%s' "$target_host"
        if [[ -n $target_user ]]; then printf ' ansible_user=%s' "$target_user"; fi
        if [[ -n $target_port ]]; then printf ' ansible_port=%s' "$target_port"; fi
        printf ' ansible_connection=ssh\n'
    } > "$tmp_inv"
    inv_args=(-i "$tmp_inv")
fi

# ---------- 3.5 远程时先验收 ssh 免密钥登录 ----------
# 单独查这一层，是为了把"网络不通""端口没开""要密码"分开报，
# 而不是等 ansible ping 抛一句笼统的 unreachable。
ssh_skip=""
for a in ${ansible_args[@]+"${ansible_args[@]}"}; do
    case $a in
        -k | --ask-pass | *ansible_password*) ssh_skip=1 ;;
    esac
done

if [[ -n $target_host && -z $ssh_skip ]]; then
    command -v ssh >/dev/null 2>&1 \
        || die "没有 ssh 客户端。sudo apt-get install -y openssh-client"

    # 不给用户名时，sshd 那边的默认就是本机当前登录名，和这里一致
    ssh_login=${target_user:-$(id -un)}
    ssh_port_args=()
    if [[ -n $target_port ]]; then ssh_port_args=(-p "$target_port"); fi

    # BatchMode=yes：不许问密码，问不出来就直接失败，正好用来验收免密钥。
    # 指纹处理和 ansible.cfg 保持一致（host_key_checking = False）。
    ssh_opts=(-o BatchMode=yes -o ConnectTimeout=8
              -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null
              -o LogLevel=ERROR)

    if ssh "${ssh_opts[@]}" ${ssh_port_args[@]+"${ssh_port_args[@]}"} \
           "${ssh_login}@${target_host}" true 2>/dev/null; then
        say "ssh      ${ssh_login}@${target_host} 免密钥登录已通"
    else
        ssh_msg=$(ssh "${ssh_opts[@]}" ${ssh_port_args[@]+"${ssh_port_args[@]}"} \
                      "${ssh_login}@${target_host}" true 2>&1 || true)
        case $ssh_msg in
            *"Permission denied"* | *"publickey"* | *"no supported authentication"*)
                port_hint=""
                if [[ -n $target_port ]]; then port_hint="-p $target_port "; fi
                die "ssh 能连到 ${target_host}${target_port:+:$target_port}，但对方不接受免密码登录。

这一层问的是 ${ssh_login} 的登录密码，--sudo-pass 管不到（那是目标机 sudo 的密码）。
先配密钥，再跑这个脚本：
  ssh-copy-id ${port_hint}${ssh_login}@${target_host}
  ssh -o BatchMode=yes ${port_hint}${ssh_login}@${target_host} 'echo ok'    # 打出 ok 就成了

目标机如果只允许密码登 ssh，先装 sshpass，再用 --ask-pass 让 ansible 自己问：
  sudo apt-get install -y sshpass
  ./scripts/deploy.sh --target ${target_user:+$target_user@}${target_host}${target_port:+:$target_port} --ask-pass --sudo-pass '...'"
                ;;
            *"Connection refused"*)
                die "连 ${target_host}${target_port:+:$target_port} 被拒绝，端口没开或者 sshd 没在跑。
在目标机上确认：sudo systemctl status ssh"
                ;;
            *"timed out"* | *"No route to host"* | *"Could not resolve"* | *"Name or service not known"*)
                die "到 ${target_host} 的网络不通。
检查 IP 有没有写错、两台机器是否在同一网段、防火墙有没有拦"
                ;;
            *)
                die "ssh 连不上 ${ssh_login}@${target_host}：
${ssh_msg:-（没有输出）}"
                ;;
        esac
    fi
elif [[ -n $target_host ]]; then
    say "ssh      跳过验收（你已用 -k / --ask-pass / ansible_password 指定密码登录）"
fi

# ---------- 4. 目标机能不能连上 ----------
# local 连接下这一步实际在验证 python3 可用；远程时还能提前暴露网络和密钥问题。
cd "$ansible_dir"
if ! ansible mos_runtime -m ping ${inv_args[@]+"${inv_args[@]}"} >/dev/null 2>&1; then
    ansible mos_runtime -m ping ${inv_args[@]+"${inv_args[@]}"} || true
    if [[ -n $target_host ]]; then
        if [[ -n $ssh_skip ]]; then
            die "ansible 没连上 ${target_host}。
你用的是密码登 ssh，检查那次密码输对没有，以及目标机有没有 python3"
        else
            die "ssh 免密钥已经通了，但 ansible 没能在 ${target_host} 上跑起来。
最常见的原因是目标机缺少 python3：sudo apt-get install -y python3"
        fi
    else
        die "目标机连不上。检查 inventory.ini，以及目标机上有没有 python3"
    fi
fi
if [[ -n $target_host ]]; then
    say "目标机  ${target_user:-<ssh 默认用户>}@${target_host}${target_port:+:$target_port}  可连接"
else
    say "目标机  可连接（inventory.ini）"
fi

# ---------- 5. 判断要不要 root，以及密码从哪来 ----------
# 只有跑 system（或没指定 tags、两个 play 都跑）时才需要 root。
tags=""
for ((i = 0; i < ${#ansible_args[@]}; i++)); do
    case ${ansible_args[i]} in
        --tags=*) tags=${ansible_args[i]#--tags=} ;;
        --tags)   tags=${ansible_args[i + 1]:-} ;;
    esac
done

if [[ -z $tags || $tags == *system* ]]; then
    # 环境变量里的文件路径，优先级低于命令行参数
    if [[ -z $pass_inline && -z $pass_file && -n ${MOS_SUDO_PASS_FILE:-} ]]; then
        pass_file=$MOS_SUDO_PASS_FILE
    fi

    if [[ -n $pass_inline ]]; then
        # 写成只有自己能读的临时文件，ansible 从文件读，密码不进它的进程参数。
        tmp_pass=$(mktemp)
        chmod 600 "$tmp_pass"
        printf '%s\n' "$pass_inline" > "$tmp_pass"
        become_args=(--become-password-file "$tmp_pass")
        say "sudo 密码  来自命令行参数"
    elif [[ -n $pass_file ]]; then
        [[ -r $pass_file ]] || die "读不到密码文件：$pass_file"
        become_args=(--become-password-file "$pass_file")
        say "sudo 密码  来自文件（${pass_file}）"
    elif [[ -n ${MOS_SUDO_PASS:-} ]]; then
        # 写到只有自己能读的临时文件，ansible 从文件读，密码不出现在进程参数里。
        tmp_pass=$(mktemp)
        chmod 600 "$tmp_pass"
        printf '%s\n' "$MOS_SUDO_PASS" > "$tmp_pass"
        become_args=(--become-password-file "$tmp_pass")
        say "sudo 密码  来自环境变量 MOS_SUDO_PASS"
    elif [[ -t 0 ]]; then
        become_args=(--ask-become-pass)
        say "play 1 需要 root，稍后请输入 sudo 密码"
    else
        die "拿不到 sudo 密码。用 --sudo-pass <密码>、--sudo-pass-file <文件>、MOS_SUDO_PASS，
或者给目标账户配免密 sudo（见 env/ansible/README.md「CI/CD 里怎么给 root」）"
    fi
fi

if [[ $(id -u) -eq 0 && ${ansible_args[*]} != *mos_owner* ]]; then
    say "警告：以 root 身份运行时必须加 -e mos_owner=<普通账户>，否则目标目录会全归 root"
fi

# ---------- 6. 交给 playbook ----------
say "开始执行 deploy_runtime.yml${ansible_args[*]:+ （参数：${ansible_args[*]}）}"
status=0
ansible-playbook deploy_runtime.yml \
    ${become_args[@]+"${become_args[@]}"} \
    ${inv_args[@]+"${inv_args[@]}"} \
    ${ansible_args[@]+"${ansible_args[@]}"} || status=$?
cleanup
trap - EXIT
exit "$status"
