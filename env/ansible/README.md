# Ansible 部署

把仓库里已经构建好的 `install/` 和脚本部署到目标机的 `$HOME/moss550w`，并按
`env/deps` 的清单补齐系统依赖和 venv。目标机上不编译。

## Ansible 装在哪：宿主机，不装进容器

**结论：装在要执行部署的那台机器上（这里是 WSL Ubuntu-22.04），不装进 docker 镜像。**

理由：

1. 部署目标是"整机"——本机 WSL、星海图 R1Pro 这类 Jetson，不是容器。要落地的位置包括
   `/opt/ros`、`/etc/apt`、`$HOME/moss550w`，都是目标机自己的文件系统。
2. 如果 ansible 跑在 `moss550w_ros2_dev` 容器里，它眼里的"本机"是容器自己：
   `127.0.0.1` 指向容器，`/home/max/moss550w` 也看不见，只能挂 docker.sock 或者 ssh 回宿主机，
   兜一圈还多两个不可控环节。
3. 宿主机已经装好：ansible-core 2.17.14，`ansible.posix 1.6.2`、`community.general 9.5.2` 都在。

什么情况下才用容器装 ansible：手上有成批的远程机器（多台 Jetson），只想固定 ansible 版本。

```bash
docker run --rm -it \
  -v "$PWD/env/ansible:/work" -v "$HOME/.ssh:/root/.ssh:ro" -w /work \
  ansible/ansible:2.17 ansible-playbook -i inventory.ini deploy_runtime.yml
```

这种用法只能连**远程**机器（`ansible_connection=ssh`），不能拿它部署"容器所在的那台宿主机"，
原因就是上面第 2 条。

## 目录

```
env/ansible/
├── ansible.cfg           基础配置（清单路径、ssh 参数）
├── inventory.ini         目标机清单：本机 local，Jetson 预留注释（--target 可绕过）
├── deploy_runtime.yml    主 playbook，两个 play
└── group_vars/all.yml    路径、清单文件名
```

## 前置条件：目标机的基础环境

这个 playbook **不负责装 ROS 2**。按约定，目标机（本机 WSL、R1Pro 等）应该已经和当前这台宿主
一样准备好了基础环境：

- `/opt/ros/humble/setup.bash` 存在（play 1 开头会检查，没有就直接停下报错）
- apt 源能装到 `ros-dev-tools`（`apt_0.02.txt` 里的这一项来自 ROS 源）
- 有 `en_US.UTF-8`，pip 能正常装包

这些属于 `env/docker/dockerfile_0.01` 那一层，装一次就固定了；playbook 只管 `env/deps`
这一层的可变部分。

## 两个 play 的分工

| play | tags | 需要 root | 内容 |
|---|---|---|---|
| 系统包 | `system` | 是 | 按 `apt_0.02.txt` 装编译、调试、诊断工具 |
| 运行环境 | `runtime` | 否 | 建 venv、同步 `install/`、放 `scripts/` |

## 部署到本机

`sudo` 需要密码，所以必须带 `--ask-become-pass`（只在 play 1 用到）：

```bash
cd env/ansible
ansible-playbook deploy_runtime.yml --ask-become-pass
```

也可以分两步跑：

```bash
ansible-playbook deploy_runtime.yml --ask-become-pass --tags system
ansible-playbook deploy_runtime.yml --tags runtime
```

不想输密码的话，用 root 会话跑，但**必须显式指定属主**，否则 `$HOME/moss550w` 会整个归 root：

```bash
wsl -u root -- bash -lc \
  'cd /home/max/workspace/efficient_dev/env/ansible && ansible-playbook deploy_runtime.yml -e mos_owner=max'
```

## CI/CD 里怎么给 root

`./scripts/deploy.sh` 会自己判断：只有要跑 play 1 时才需要 sudo 密码。

本地手动跑，直接写在命令行上最省事：

```bash
./scripts/deploy.sh --sudo-pass '你的密码'
```

密码里有空格或特殊符号时用单引号包住。脚本会把它写进临时文件再交给 ansible，
ansible 那层的 `ps` 看不到明文；但**你自己的这条命令会留在 shell 历史里**，
旁边有人的机器上注意一下，或者前面加个空格（配合 `HISTCONTROL=ignorespace`）。

流水线里没有终端，`--ask-become-pass` 等不到输入，所以有下面三条路，按推荐程度排：

**1. 免密 sudo（推荐，脚本里彻底没有密码）**

目标机只给部署账户放开 `apt-get`，不需要整个 `NOPASSWD:ALL`：

```bash
echo 'max ALL=(root) NOPASSWD: /usr/bin/apt-get' | sudo tee /etc/sudoers.d/ansible-apt
sudo chmod 440 /etc/sudoers.d/ansible-apt
sudo visudo -c
```

配好之后 `./scripts/deploy.sh` 在流水线里直接就能跑，不需要任何 secret。
只放开 `apt-get` 就够：play 1 里只有 apt 模块要 root，`dpkg` 是它自己调起的子进程。

容器里的 `create_container_user.sh` 已经给容器内用户配了 `NOPASSWD:ALL`，所以在容器里
跑不需要这一步。

**2. 环境变量 `MOS_SUDO_PASS`**

```bash
MOS_SUDO_PASS='...' ./scripts/deploy.sh
```

脚本会把密码写进一个只有自己能读的临时文件，交给 `ansible-playbook --become-password-file`，
跑完立刻删掉。密码不会出现在进程参数里（`ps` 看不到），但要放在 CI 的 secret 变量里，
别在流水线里开 `set -x`。

**3. 密码文件 `--sudo-pass-file`**

```bash
./scripts/deploy.sh --sudo-pass-file /run/secrets/sudo_pass
```

适合把 secret 挂成文件的环境（Kubernetes secret、docker secret）。也可以只设
`MOS_SUDO_PASS_FILE=/run/secrets/sudo_pass`，效果一样。

GitHub Actions：

```yaml
- name: 部署到目标机
  env:
    MOS_SUDO_PASS: ${{ secrets.SUDO_PASS }}
  run: ./scripts/deploy.sh
```

GitLab CI：

```yaml
deploy:
  script:
    - ./scripts/deploy.sh
  variables:
    MOS_SUDO_PASS: $SUDO_PASS   # 在 CI/CD Variables 里设成 Masked
```

三种都没提供、又不在终端里时，脚本会直接停下并列出这三条路，不会挂在等输入上。

## 部署到 Jetson

指定目标机有两种方式，任选一种。

**1. 命令行直接给（推荐，临时换机器时用）**

```bash
./scripts/deploy.sh --target r1pro@192.168.1.100 --sudo-pass '目标机上的密码'
```

`--target` 写法是 `[用户@]主机[:端口]`。给了它之后就**完全不读 `inventory.ini`**：
脚本现写一份只含这台机器的临时清单（组名仍是 `mos_runtime`，playbook 不用改），
跑完立刻删掉。不给用户名时用 ssh 的默认用户名，一般就是你当前登录的账户名。

`--sudo-pass` 在这里给的是**目标机上 sudo 的密码**，和 ssh 登录密码是两回事。

**2. 写进 `inventory.ini`（固定几台机器时用）**

取消 `r1pro` 那一行注释并填实际地址：

```ini
[mos_runtime]
r1pro ansible_host=192.168.1.100 ansible_user=r1pro
```

之后不用带 `--target`，直接 `./scripts/deploy.sh`；机器多了可以用
`--limit r1pro` 只做其中一台。

**ssh 要先配好免密钥登录**

`--target` 走的是 ssh，所以先 `ssh-copy-id r1pro@192.168.1.100`，
确认 `ssh r1pro@192.168.1.100` 不用输密码就能进去。实在要用密码登 ssh，
加 `--ask-pass`（这个脚本不认识的参数都会原样传给 `ansible-playbook`）。

`deploy.sh` 在 `--target` 的情况下会自己先验收一次免密钥，用的是
`ssh -o BatchMode=yes`，也就是"不许问密码"。验收不过就直接停下，并按原因分开报：

| 现象 | 说明 |
|---|---|
| `Connection refused` | 端口没开或 sshd 没跑，`sudo systemctl status ssh` |
| `Permission denied (publickey,...)` | ssh 能连上，但对方不认你的钥匙，去 `ssh-copy-id` |
| `timed out` / `No route to host` | 网络不通，IP 或网段或防火墙的问题 |

用了 `--ask-pass` 或 `ansible_password` 时这一步会跳过，密码交给 ansible 自己问。

部署本机别用 `--target`：那会绕一圈 ssh 回到自己，直接不带参数跑，走 local 连接。

ARM 机器上请在目标机本地重建 venv（playbook 就是这么做的），不要从 x86 复制虚拟环境。
另外 `install/` 里的二进制是 x86_64 的，ARM 目标机得在目标机或对应环境里重新构建
`install/`，playbook 只负责搬运。

## 部署后的目录

```
$HOME/moss550w/
├── install/                   仓库 install/ 的镜像（rsync --delete 保持同步）
│   ├── scripts/               构建时复制进来的根入口
│   │   ├── run.sh             启动：遍历各包自己的 scripts/run.sh
│   │   ├── kill.sh            停止：遍历各包自己的 scripts/kill.sh
│   │   └── lib/
│   │       ├── paths.sh       往上找工作区根（源码树和 install 里都能认）
│   │       ├── node.sh        进程管理（启动时间校验、按 包/可执行 隔离 PID）
│   │       └── venv.sh        按顺序找 venv
│   ├── mos550_publisher/
│   │   ├── lib/ share/        colcon 产物
│   │   └── scripts/           该包自己的 run.sh、kill.sh
│   └── mos550_subscriber/     同上
├── .venv/                     venv_0.02.txt 建的虚拟环境
└── log/nodes/                 每个 <包>.<可执行> 一份日志
```

启停入口在 `install/scripts/` 下，跟着产物走，所以部署只需要搬 `install/` 一个目录；
一个包想加节点，改它自己的 `install/<包>/scripts/run.sh` 即可，根入口不用动。

启动和停止：

```bash
$HOME/moss550w/install/scripts/run.sh
$HOME/moss550w/install/scripts/kill.sh
```

## 反复部署：原地覆盖

每次跑 `runtime` 都往同一个 `$HOME/moss550w` 写，不保留历史副本：

1. 如果 `install/scripts/kill.sh` 已经存在，先跑一次停掉还在跑的节点，避免覆盖 `.so` 时旧进程还在用旧库。
2. `install/` 用 `rsync -a --delete` 同步：只传改动的文件，仓库里已经没有的包目录会被删掉。启停脚本也在 `install/` 里，一并更新。
3. `.venv` 用 `creates` 判断，已经存在就跳过创建，接着按清单升级依赖。

想留旧版本的话，部署前手工改名：

```bash
mv $HOME/moss550w $HOME/moss550w.bak.$(date +%Y%m%d%H%M%S)
```

改完名的目录也能直接跑：`venv/bin/python` 是指向系统 python 的相对符号链接，整个目录
搬走后仍然找得到自己的 `site-packages`。但 `bin/activate` 里记的是绝对路径，所以
`run.sh` 从不用 `source activate`，而是直接指定 `$venv/bin/python`。

## 幂等

| 对象 | 幂等方式 |
|---|---|
| apt 包 | `state=present` |
| venv | `creates: {{ venv_dir }}/bin/python`，已存在就跳过 |
| venv 依赖 | `pip` 模块逐包比对，满足就不动 |
| `install/` | `rsync -a --delete --itemize-changes`，只传差异并清掉旧包；启停脚本在其中一并更新 |
| `.bashrc` | `lineinfile`，同一行只写一次 |

## venv 怎么找

`install/scripts/lib/venv.sh` 提供 `resolve_moss550w_venv`，按顺序试，第一个 `bin/python` 存在的就用：

1. `MOS550W_VENV`（或 `MOS550W_SUBSCRIBER_VENV`）显式指定
2. `<工作区>/.venv` —— 部署环境，install 和 .venv 在同一层
3. `/opt/moss550w/.venv` —— docker 镜像里

"工作区相对位置"排在 `/opt` 前面，所以同一份脚本在部署目录和容器里都能用，
不用改代码也不用判断当前是哪种环境。

工作区根由 `install/scripts/lib/paths.sh` 的 `resolve_ws_root` 往上找出来：
哪个目录下面有 `install/setup.bash`，那个目录就是根。源码树里从 `scripts/lib` 往上找到仓库根，
部署目录里从 `install/scripts/lib` 往上找到 `$HOME/moss550w`，两边都不用改路径。

## 和 docker 版的关系

`env/docker/` 和这套 Ansible 是两条并行的路，共用同一份 `env/deps` 清单：

- docker：开发用，整个仓库挂在 `/HomeInDocker`，改完源码直接 `scripts/build.sh` 再 `scripts/run.sh`。
- ansible：部署用，只搬构建好的 `install/`（里面已经带上了启停脚本）。

两边跑的根入口是同一份 `scripts/run.sh`：它遍历 `install/*/scripts/run.sh`，
源码树里的 `install/` 和部署目录里的 `install/` 结构完全一样，所以不需要再区分环境，也没有模板。
