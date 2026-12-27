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

`run.sh` 在后台先启动订阅者，再启动发布者。重复运行会跳过已启动的节点。`kill.sh` 按相反顺序向当前用户在这个工作区启动的节点发送 SIGTERM。请用同一用户在同一容器内执行启停。每次新启动会覆盖该节点的 `log/nodes/<包名>.log`。

| 包 | 作用 |
| --- | --- |
| `grimlock_common_cpp` | 提供动态库 `libgrimlock_common_cpp.so` 和 `sub(a, b)` |
| `grimlock_common_py` | 提供 `from grimlock_common_py import multi` |
| `grimlock_interfaces` | 用 `rosidl` 生成 `Difference.msg` 的语言绑定和类型支持库。添加 `.srv` 或 `.action` 时在包内 `CMakeLists.txt` 登记 |
| `grimlock_publisher` | 每秒调用 `sub(计数值, 1)`，通过 `/difference` 发布 `float64 value` |
| `grimlock_subscriber` | 调用 `multi(value, 2)`，用 NumPy 计算最近五个乘积的均值 |

例如依次收到 `0, 1, 2, 3, 4` 时，订阅者最后一条日志包含 `received=4.0 product=8.0 mean=4.0`。启动日志会显示实际导入的 NumPy 路径。

## 单包开发

根构建脚本按 `package.xml` 的依赖顺序调用各包的 `scripts/build.sh`。单独运行一个包的构建脚本时，colcon 会一并构建它在工作区中的依赖。新增可执行包时，还需在根目录的 `scripts/run.sh` 和 `scripts/kill.sh` 中安排启停顺序。

```bash
./src/grimlock_subscriber/scripts/build.sh
./src/grimlock_subscriber/scripts/run.sh
./src/grimlock_subscriber/scripts/kill.sh
```

订阅者的构建和运行脚本默认显式调用 `/opt/grimlock/.venv/bin/python`，不会修改当前终端的 `PATH`。若要为订阅者单独指定环境，在构建和运行前设置 `GRIMLOCK_SUBSCRIBER_VENV` 为该 venv 的目录。需要保证它能导入 ROS 2 的 Python 模块和 NumPy。

构建脚本读取当前 Linux 环境的 `uname -m`。在 `aarch64`、`arm64` 和其他 ARM 平台传入 `-DGRIMLOCK_ARM:BOOL=ON`，在 x86_64 上传入 `OFF`。该参数用于原生构建。部署到 Jetson 时，请在目标架构上重新构建，并为不同架构保留独立的 `build/` 和 `install/` 目录。

## 构建选项和测试

```bash
./scripts/build.sh --symlink-install --cmake-args -DCMAKE_BUILD_TYPE=RelWithDebInfo
source install/setup.bash
"${GRIMLOCK_SUBSCRIBER_VENV:-/opt/grimlock/.venv}/bin/python" /usr/bin/colcon test \
    --base-paths src --return-code-on-test-failure
colcon test-result --verbose
```

默认使用 colcon 的分包安装布局。如选择 `--merge-install`，请在干净的工作区使用，并在构建和测试时都传入该参数。
