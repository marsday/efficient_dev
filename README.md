# moss550w ROS 2 工作区

开发环境为 Ubuntu 22.04、ROS 2 Humble 和 colcon。宿主机在仓库根目录执行 `bash env/docker/start_docker.sh -c`，使用官方源时省略 `-c`。脚本将整个仓库挂到 `/HomeInDocker`，容器名为 `<用户名>_moss550w_dev_<镜像版本>`。

## 构建、运行和停止

在容器中执行以下命令。原生 Ubuntu 配好相同的[依赖和 venv](env/deps/README.md) 后，可直接在仓库根目录执行 `./scripts/` 下的命令。

```bash
cd /HomeInDocker
./scripts/build.sh
./scripts/run.sh
# 等几秒后查看结果
tail -n 10 log/nodes/mos550_subscriber.log
./scripts/kill.sh
```

根目录的 `scripts/run.sh` 和 `scripts/kill.sh` 按顺序遍历 `install/*/scripts/run.sh`（`kill.sh` 同理）。这两个位置是构建时复制进去的：根入口从 `scripts/` 复制到 `install/scripts/`（连同 `lib/`），各包的入口从 `src/<包>/scripts/` 复制到 `install/<包>/scripts/`。所以源码树和部署目录走的是同一套逻辑，只搬 `install/` 到目标机就能启停。缺少对应脚本的包会自动跳过，包之间没有指定的启停顺序。某个脚本失败时，根脚本会报告路径，继续执行其余脚本，最后返回非零退出码。启动失败时，已启动的节点会继续运行。

一个包要起几个可执行程序，就在它自己的 `scripts/run.sh` 里写几次 `start_node <包名> <可执行文件名> [...]`。每个 `<包名>.<可执行名>` 各有一套 PID 文件、锁和日志，同一个包里放多个节点不会互相覆盖状态或互相挡着起不来。

两个示例节点在后台运行，重复启动时会跳过已运行的节点。停止脚本向当前用户在这个工作区启动的节点发送 SIGTERM。请用同一用户在同一容器内执行启停。每次新启动会覆盖该节点的 `log/nodes/<包名>.<可执行名>.log`。

| 包 | 作用 |
| --- | --- |
| `mos550_common_cpp` | 提供动态库 `libmos550_common_cpp.so` 和 `sub(a, b)` |
| `mos550_common_py` | 提供 `from mos550_common_py import multi` |
| `mos550_interfaces` | 用 `rosidl` 生成 `Difference.msg` 的语言绑定和类型支持库。添加 `.srv` 或 `.action` 时在包内 `CMakeLists.txt` 登记 |
| `mos550_publisher` | 每秒调用 `sub(计数值, 1)`，通过 `/difference` 发布 `float64 value` |
| `mos550_subscriber` | 调用 `multi(value, 2)`，用 NumPy 计算最近五个乘积的均值 |

例如依次收到 `0, 1, 2, 3, 4` 时，订阅者最后一条日志包含 `received=4.0 product=8.0 mean=4.0`。启动日志会显示实际导入的 NumPy 路径。

## 单包开发

根构建脚本按 `package.xml` 的依赖顺序调用各包的 `scripts/build.sh`。每个包在自己的 `build.sh` 末尾用 `install_package_scripts <包名> run.sh kill.sh` 声明"这个包的哪些脚本要跟着产物走"，它们会被复制到 `install/<包>/scripts/`；声明之外的旧副本会被清掉，所以换脚本名之后不用手工收拾。单独运行一个包的构建脚本时，colcon 会一并构建它在工作区中的依赖。新增 `src/<包名>/` 下的可执行包时，在包内提供 `scripts/run.sh`、`scripts/kill.sh`，并在 `build.sh` 里补上那行声明即可；纯库或纯接口包不用声明，`install` 下也就不会出现 `scripts/`。

```bash
./src/mos550_subscriber/scripts/build.sh
./src/mos550_subscriber/scripts/run.sh
./src/mos550_subscriber/scripts/kill.sh
```

订阅者的 `build.sh` 会 `source "$venv/bin/activate"`：构建只在容器里做，那边 venv 位置固定，需要借它拿到 pip。`run.sh` 不激活环境，而是直接指定 `$venv/bin/python` 执行节点入口，所以 venv 被整体挪到别处之后仍然能跑。两者都在各自的 Bash 进程里，当前终端不受影响。

venv 的位置按 `scripts/lib/venv.sh` 里的顺序探测，第一个 `bin/python` 存在的就用：环境变量 `MOS550W_VENV`（或 `MOS550W_SUBSCRIBER_VENV`）显式指定 → `<工作区>/.venv` → `/opt/moss550w/.venv`。

根脚本逐包构建时，`mos550_common_py` 仍使用系统 Python。单独运行订阅者的 `build.sh` 时，`colcon` 会通过 `--packages-up-to` 在订阅者的环境中一并构建工作区内的依赖。

若要给订阅者单独指定环境，在构建和启动前将 `MOS550W_SUBSCRIBER_VENV` 设为该 venv 的绝对路径。该环境需要能导入 `colcon` 所需的模块、ROS 2 Python 模块和 NumPy。切换环境后，先停止已运行的订阅者，再重新构建和启动。

构建脚本默认读取当前 Linux 环境的 `uname -m`：`aarch64`、`arm64` 和其他 ARM 平台传 `-DMOS550W_ARM:BOOL=ON`，x86_64 传 `OFF`。要强制指定就加 `-a`（或 `--arm=OFF`），它会覆盖自动判断。

编译类型默认是 `Debug`。加 `-r` 改用 `RelWithDebInfo`，即开了优化但保留调试信息，适合发布。两个参数可以叠加：

```bash
./scripts/build.sh -a -r      # 强制 ARM=ON + release 带调试信息
```

改过 `CMakeLists.txt` 想从零重编，先清一次再编。`--clean` 只删 `build/` 和 `install/`，不编译，也不传给 colcon。`log/` 不会被清，节点运行记录还在。

```bash
./scripts/build.sh --clean              # 只清理
./scripts/build.sh --clean && ./scripts/build.sh -a -r   # 清干净再按 ARM + release 编
```

如果只是改了 CMake 配置、想保留大部分编译产物，用 colcon 自带的 `--cmake-clean-cache`，不用先删目录：

```bash
./scripts/build.sh --cmake-clean-cache
```

`MOS550W_ARM` 目前只是个编译期宏，落到代码上就是 `mos550_publisher` 启动时打印的那行 `MOS550W_ARM=1`；它不改变目标架构，也不改变代码走哪条分支。部署到 Jetson 时仍要在目标架构上重新构建，并为不同架构保留独立的 `build/` 和 `install/` 目录。

## 构建选项和测试

```bash
./scripts/build.sh -r                                 # 等价于 -DCMAKE_BUILD_TYPE=RelWithDebInfo
./scripts/build.sh --symlink-install                  # 其它 colcon 参数照旧透传
./scripts/build.sh --symlink-install --cmake-args -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
(
    set -e
    source install/setup.bash
    source "${MOS550W_SUBSCRIBER_VENV:-/opt/moss550w/.venv}/bin/activate"
    python /usr/bin/colcon test --base-paths src --return-code-on-test-failure
    colcon test-result --verbose
)
```

默认使用 colcon 的分包安装布局。如选择 `--merge-install`，请在干净的工作区使用，并在构建和测试时都传入该参数。

## CI

仓库根的 `.gitlab-ci.yml` 把编译和发布分成两条：`build` 先用仓库自己的 `env/docker/start_docker.sh` 备好镜像和容器，再进容器跑 `scripts/build.sh`，产物 `install/` 存成 artifacts；`deploy` 拿这份 artifacts 调 `scripts/deploy.sh`。

编译那步实际做的是：

```bash
MOS550W_NO_ENTER=true bash env/docker/start_docker.sh -c     # 建镜像 + 建/起容器，不进入
docker exec -u max -w /HomeInDocker <容器> bash -c "bash ./scripts/build.sh -a"
```

`MOS550W_NO_ENTER=true` 不能省：`start_docker.sh` 结尾会 `docker exec -it` 进容器，CI 里没有终端，会报 `the input device is not a TTY` 并卡在那里。容器挂载的 `/HomeInDocker` 就是这次 CI 的工作目录，所以编译产物直接落在 runner 的文件系统上，artifacts 才收得到。

| 变量 | 默认 | 作用 |
| --- | --- | --- |
| `BUILD_ARGS` | `-a` | 传给 `scripts/build.sh`。`-a` 就是强制 ARM=ON + Debug，改成 `-a -r` 即 release |
| `MOS_TARGET` | 空 | 空表示部署 runner 所在本机；填 `max@192.168.1.100:2222` 则走 ssh 部署到远程 |
| `MOS_SUDO_PASS` | `nvidia` | 目标机上 sudo 的密码，后续建议改成 CI/CD 变量里的 Masked 值 |
| `MOS_RECREATE_CONTAINER` | `false` | 设成 `true` 会先删掉旧容器再重建，`dockerfile_0.0x` 改过时用 |

只需要一个 shell 执行器 runner（标签 `moss550w-shell`）：

- **以 max 身份运行**：`gitlab-runner install --user max --working-directory /home/max/gitlab-runner`。换成默认的 `gitlab-runner` 账户，容器内的用户映射和 `$HOME/moss550w` 都会落到那个账户下，max 反而看不见也起不了节点。
- max 要在 `docker` 组里，编译阶段要 `docker build` / `docker run` / `docker exec`。
- 装好 `ansible-core` 和 `rsync`，发布阶段用。

部署部分的细节见 [env/ansible/README.md](env/ansible/README.md)。
