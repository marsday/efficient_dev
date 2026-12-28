# Grimlock ROS 2 工作区

开发环境为 Ubuntu 22.04、ROS 2 Humble 和 colcon。宿主机在仓库根目录执行 `bash env/docker/start_docker.sh -c`，使用官方源时省略 `-c`。脚本将整个仓库挂到 `/HomeInDocker`，工作区容器名以 `_ws` 结尾。原来只挂载 `env/` 的容器会保留。

## 构建、运行和停止

在容器中执行以下命令。原生 Ubuntu 配好相同的[依赖和 venv](env/deps/README.md) 后，可直接在仓库根目录执行 `./scripts/` 下的命令。

```bash
cd /HomeInDocker
./scripts/build.sh
./scripts/run.sh
# 等几秒后查看结果
tail -n 10 log/nodes/grimlock_subscriber.log
./scripts/kill.sh
```

根目录的 `scripts/run.sh` 和 `scripts/kill.sh` 分别遍历 `src/*/scripts/run.sh` 和 `src/*/scripts/kill.sh`。缺少对应脚本的包会自动跳过，包之间没有指定的启停顺序。某个脚本失败时，根脚本会报告路径，继续执行其余脚本，最后返回非零退出码。启动失败时，已启动的节点会继续运行。

两个示例节点在后台运行，重复启动时会跳过已运行的节点。停止脚本向当前用户在这个工作区启动的节点发送 SIGTERM。请用同一用户在同一容器内执行启停。每次新启动会覆盖该节点的 `log/nodes/<包名>.log`。

| 包 | 作用 |
| --- | --- |
| `grimlock_common_cpp` | 提供动态库 `libgrimlock_common_cpp.so` 和 `sub(a, b)` |
| `grimlock_common_py` | 提供 `from grimlock_common_py import multi` |
| `grimlock_interfaces` | 用 `rosidl` 生成 `Difference.msg` 的语言绑定和类型支持库。添加 `.srv` 或 `.action` 时在包内 `CMakeLists.txt` 登记 |
| `grimlock_publisher` | 每秒调用 `sub(计数值, 1)`，通过 `/difference` 发布 `float64 value` |
| `grimlock_subscriber` | 调用 `multi(value, 2)`，用 NumPy 计算最近五个乘积的均值 |

例如依次收到 `0, 1, 2, 3, 4` 时，订阅者最后一条日志包含 `received=4.0 product=8.0 mean=4.0`。启动日志会显示实际导入的 NumPy 路径。

## 单包开发

根构建脚本按 `package.xml` 的依赖顺序调用各包的 `scripts/build.sh`。单独运行一个包的构建脚本时，colcon 会一并构建它在工作区中的依赖。新增 `src/<包名>/` 下的可执行包时，在包内提供 `scripts/run.sh` 和 `scripts/kill.sh` 即可，根脚本会自动发现它们。

```bash
./src/grimlock_subscriber/scripts/build.sh
./src/grimlock_subscriber/scripts/run.sh
./src/grimlock_subscriber/scripts/kill.sh
```

订阅者的 `build.sh` 和 `run.sh` 都会在各自的 Bash 进程中执行 `source "$venv/bin/activate"`，默认激活 `/opt/grimlock/.venv`。订阅者及其子进程会继承激活后的 `PATH` 和 `VIRTUAL_ENV`，当前终端不受影响。

根脚本逐包构建时，`grimlock_common_py` 仍使用系统 Python。单独运行订阅者的 `build.sh` 时，`colcon` 会通过 `--packages-up-to` 在订阅者的环境中一并构建工作区内的依赖。

若要给订阅者单独指定环境，在构建和启动前将 `GRIMLOCK_SUBSCRIBER_VENV` 设为该 venv 的绝对路径。该环境需要能导入 `colcon` 所需的模块、ROS 2 Python 模块和 NumPy。切换环境后，先停止已运行的订阅者，再重新构建和启动。

构建脚本读取当前 Linux 环境的 `uname -m`。在 `aarch64`、`arm64` 和其他 ARM 平台传入 `-DGRIMLOCK_ARM:BOOL=ON`，在 x86_64 上传入 `OFF`。该参数用于原生构建。部署到 Jetson 时，请在目标架构上重新构建，并为不同架构保留独立的 `build/` 和 `install/` 目录。

## 构建选项和测试

```bash
./scripts/build.sh --symlink-install --cmake-args -DCMAKE_BUILD_TYPE=RelWithDebInfo
(
    set -e
    source install/setup.bash
    source "${GRIMLOCK_SUBSCRIBER_VENV:-/opt/grimlock/.venv}/bin/activate"
    python /usr/bin/colcon test --base-paths src --return-code-on-test-failure
    colcon test-result --verbose
)
```

默认使用 colcon 的分包安装布局。如选择 `--merge-install`，请在干净的工作区使用，并在构建和测试时都传入该参数。
