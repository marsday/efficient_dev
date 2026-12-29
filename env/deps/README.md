# moss550w 开发环境依赖

`dockerfile_0.01` 提供 Ubuntu 22.04、系统 Python 3.10 和 ROS 2 Humble。`dockerfile_0.02` 读取以下清单并创建公共虚拟环境 `/opt/moss550w/.venv`。**进入容器时默认使用系统 `python3`，公共环境按需激活。**

| 清单 | 安装位置 | 维护方式 |
| --- | --- | --- |
| [apt_0.02.txt](apt_0.02.txt) | 容器系统 | 每行一个 apt 包名，支持空行和 `#` 注释 |
| [venv_0.02.txt](venv_0.02.txt) | `/opt/moss550w/.venv` | 使用 pip requirements 格式，当前包含 NumPy 和 mypy |

## 构建和更新

修改清单后，在仓库根目录重新运行启动脚本。使用国内源时加 `-c`。

```bash
bash env/docker/start_docker.sh -c
```

脚本复用已有的 `0.01`，沿用它的源配置。Docker 根据清单变化重建 `0.02` 的相关层。已有的同名容器如果挂载的不是当前仓库，脚本会要求先给它改名；如果镜像是容器创建之后重建的，脚本会提示用 `docker rm -f <容器名>` 重建容器再进入。

## 在当前终端切换环境

交互式 Bash 已加载 ROS 2 Humble。下面的命令可以检查激活前后的解释器和 NumPy 路径。

```bash
command -v python3                         # /usr/bin/python3
source /opt/moss550w/.venv/bin/activate
command -v python3                         # /opt/moss550w/.venv/bin/python3
python -c 'import rclpy, numpy; print(numpy.__file__)'
python -m mypy --version
deactivate
command -v python3                         # /usr/bin/python3
```

激活只影响当前 Shell 和随后启动的子进程。切换到另一个包的环境前，先执行 `deactivate`。公共环境使用 `--system-site-packages`，可读取系统安装的 Python 依赖。

## 多个 ROS 2 包使用不同依赖时

镜像目前只创建公共环境。需要其他版本的包可以另建独立 venv，并在各自的终端中激活。独立 venv 不会自动继承公共 venv 的第三方库。

`mos550_subscriber` 的 `scripts/build.sh` 会激活该包的环境；`scripts/run.sh` 不激活，直接指定 `$venv/bin/python` 运行节点入口。根脚本为每个包启动独立的 Bash 进程，因此包脚本退出后无需在当前终端执行 `deactivate`。下面可以在容器内检查订阅者使用的环境。

```bash
(
    set -e
    source /opt/ros/humble/setup.bash
    venv="${MOS550W_SUBSCRIBER_VENV:-/opt/moss550w/.venv}"
    source "$venv/bin/activate"
    echo "$VIRTUAL_ENV"
    python -c 'import sys, rclpy, numpy; print(sys.executable, numpy.__file__)'
)
```

`/usr/bin/colcon` 的首行指定了系统 Python，直接执行它会沿用该解释器。订阅者激活环境后用 `python /usr/bin/colcon build ...` 构建，此时 `python` 由激活后的 `PATH` 解析；运行时则直接用 `$venv/bin/python` 执行已安装的节点入口，不依赖 `PATH`。若使用独立环境，在构建和启动前设置 `MOS550W_SUBSCRIBER_VENV`，并确保该环境能访问系统的 ROS 2 和 colcon 依赖。

## 原生部署

后续 Ansible 可复用这两份清单。`apt_0.02.txt` 包含编译和调试工具，部署时按目标机需求选择。Jetson 上应使用目标机的系统 Python 重新创建 venv，再通过该环境的 `python -m pip install -r venv_0.02.txt` 安装依赖。不要直接复制 x86 开发机的虚拟环境。
