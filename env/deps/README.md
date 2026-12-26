# Grimlock 开发环境依赖

`dockerfile_0.01` 提供 Ubuntu 22.04、系统 Python 3.10 和 ROS 2 Humble。`dockerfile_0.02` 读取以下清单并创建公共虚拟环境 `/opt/grimlock/.venv`。**进入容器时默认使用系统 `python3`，公共环境按需激活。**

| 清单 | 安装位置 | 维护方式 |
| --- | --- | --- |
| [apt_0.02.txt](apt_0.02.txt) | 容器系统 | 每行一个 apt 包名，支持空行和 `#` 注释 |
| [venv_0.02.txt](venv_0.02.txt) | `/opt/grimlock/.venv` | 使用 pip requirements 格式，当前包含 NumPy 和 mypy |

## 构建和更新

修改清单后，在仓库根目录重新运行启动脚本。使用国内源时加 `-c`。

```bash
bash env/docker/start_docker.sh -c
```

脚本复用已有的 `0.01`，沿用它的源配置。Docker 根据清单变化重建 `0.02` 的相关层。如果同名容器仍使用旧镜像，脚本会提示先给旧容器改名。保留所需数据后按提示操作，再运行启动脚本。

## 在当前终端切换环境

交互式 Bash 已加载 ROS 2 Humble。下面的命令可以检查激活前后的解释器和 NumPy 路径。

```bash
command -v python3                         # /usr/bin/python3
source /opt/grimlock/.venv/bin/activate
command -v python3                         # /opt/grimlock/.venv/bin/python3
python -c 'import rclpy, numpy; print(numpy.__file__)'
python -m mypy --version
deactivate
command -v python3                         # /usr/bin/python3
```

激活只影响当前 Shell 和随后启动的子进程。切换到另一个包的环境前，先执行 `deactivate`。公共环境使用 `--system-site-packages`，可读取系统安装的 Python 依赖。

## 多个 ROS 2 包使用不同依赖时

镜像目前只创建公共环境。需要其他版本的包可以另建独立 venv，并在各自的终端中激活。独立 venv 不会自动继承公共 venv 的第三方库。

在自动化脚本中，先加载 ROS 2，再为每个进程指定对应的解释器。下面用公共环境演示，无需激活即可运行。

```bash
source /opt/ros/humble/setup.bash
/opt/grimlock/.venv/bin/python -c 'import rclpy, numpy; print(numpy.__version__)'
```

如果 Python 入口脚本首行固定为 `#!/usr/bin/python3`，激活 venv 后直接执行它仍会调用系统 Python。对于 `ament_python` 包，可在已准备好依赖的 ROS 2 工作区根目录，用目标解释器运行 `colcon`，将 `my_package` 替换为实际包名。

```bash
/opt/grimlock/.venv/bin/python /usr/bin/colcon build --packages-select my_package
```

## 原生部署

后续 Ansible 可复用这两份清单。`apt_0.02.txt` 包含编译和调试工具，部署时按目标机需求选择。Jetson 上应使用目标机的系统 Python 重新创建 venv，再通过该环境的 `python -m pip install -r venv_0.02.txt` 安装依赖。不要直接复制 x86 开发机的虚拟环境。
