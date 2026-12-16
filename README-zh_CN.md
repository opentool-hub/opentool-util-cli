# OpenTool CLI

[English](README.md) | 中文

OpenTool 命令行工具：向 OpenTool Hub 发布 Tool，并通过 OpenTool Daemon 管理本地
OpenTool Server。

---

## 功能

- 通过浏览器辅助登录 Hub，凭据按 Registry 隔离
- 搜索 Tool，并发布单平台或多平台 `.ots`
- 通过 daemon 管理本地 OpenTool Server 和 Tool 实例
- 通过 sudo 管理守护进程 API Key（创建、查看、删除）

---

## 安装

请使用 Dart 3.13 或更高版本，并将 [pub 缓存的 bin 目录](https://dart.dev/tools/pub/cmd/pub-global#running-a-script-from-your-path)加入 `PATH`。

```sh
dart pub global activate opentool_cli
opentool --version
```

查看 CLI 自身版本无需启动 daemon。管理本地服务前，请单独启动 OpenTool Daemon，再运行 `opentool version --json` 检查兼容性。

## 构建

编译前先解析依赖。已有的工作目录在 `pubspec.yaml` 更新后也需要执行此命令：

```bash
dart pub get
```

### macOS / Linux:
```bash
dart compile exe bin/opentool.dart -o build/opentool
chmod +x build/opentool
./build/opentool --help
```

### Windows:
```bash
dart compile exe bin/opentool.dart -o build/opentool.exe
build\opentool.exe --help
```

---

## 使用

### OpenTool Hub

```bash
opentool login
opentool login http://localhost:8080
printf '%s' "$OPENTOOL_TOKEN" | opentool login --token-stdin
opentool whoami
opentool logout

opentool search file
opentool search file --category developer-tools --os linux --arch arm64
opentool search file --json

opentool push litevar/file:1.2.3
opentool push file:1.2.3
opentool push file:1.2.3 --namespace litevar
opentool push litevar/file:1.2.3 dist/file-macos-arm64.ots
opentool push litevar/file:1.2.3 dist/*.ots
opentool push litevar/file:1.2.3 dist/*.ots --draft --json

# 通过本地 daemon 注册精确的已发布版本
opentool pull litevar/file:1.2.3
opentool pull litevar/file:1.2.3 --registry https://www.opentool-hub.com
```

`login`、`search` 和 `push` 由 CLI 直接访问 Hub，不要求 daemon 已启动。
`pull` 会把解析出的 Artifact 注册进本地运行时。本 CLI 只支持 OpenTool Daemon
0.5.2，要求 API version 2 以及 `artifactRegistryV2`、`buildSseTerminalV1`、
`pullSseV1`、`startToolTerminalV1`、`toolMaterializationV1` capabilities。daemon 可以独立
运行，使用 CLI 生命周期命令并不要求 AgentOS。Pull 进度阶段依次为
`resolving`、`downloading`、`verifying`、`registering` 和 `ready`。

`opentool tool start` 直接遵循 daemon 0.5 的终态协议：仅在收到 `DONE` 后完成；
收到 `ERROR` 或流在终态事件前关闭时，以非零状态码退出。CLI 等待终态期间会
分别转发启动进程的 stdout 和 stderr。

默认 Registry 是 `https://www.opentool-hub.com`。Registry 选择优先级依次为：
命令位置参数或 `--registry`、`OPENTOOL_REGISTRY`、用户配置中的当前 Registry、
默认 Registry。只有 loopback 开发环境允许 HTTP。

`push` 可使用完整的 `NAMESPACE/TOOL:SEMVER` 引用，也可使用简写
`TOOL:SEMVER`。使用简写时，如果登录用户只有一个 active Publisher namespace，
CLI 会自动补全；存在多个 namespace 时必须在引用中指定，或使用 `--namespace`；
没有 active namespace 时会在检查 artifact 之前失败。显式指定的 namespace 也必须
属于当前登录用户的 active membership。如果 Tool 尚不存在，CLI 会先使用名称生成
默认展示信息并自动创建，然后继续上传和发布。每个 `.ots`
必须包含根目录唯一的
`Opentoolfile.json`，且入口路径安全、文件真实存在；Published Version 已有平台
不可变，但允许追加新平台。manifest 显式声明的 `abi` 优先；旧制品未声明时，
Linux 固定使用 `glibc`，其他系统使用 `native`。
省略文件路径时，CLI 会从当前目录、可执行文件附近或
`OPENTOOL_SERVER_DIR` 指定的 Server bundle 中查找 `<tool>/server.json`，并上传其中
所有实际存在的平台 artifact；显式传入 `.ots` 路径仍然受支持。
常用选项包括 `--release-notes`、`--release-notes-file`、`--namespace`、
已废弃的 `--linux-abi`、`--draft`、`--max-concurrent 1..8`、
`--quiet` 和 `--json`。

Hub 命令结果写 stdout，进度和错误写 stderr；`--json` 的 stdout 只包含一个
`{ "schemaVersion": 1, ... }` 文档。稳定退出码：`0` 成功、`2` 参数或本地
Artifact 错误、`3` 登录错误、`4` Publisher 权限错误、`5` 不可变或状态冲突、
`6` 服务端 Artifact 校验失败、`7` Hub/OSS/网络暂时不可用。

### Daemon 管理

```bash
opentool --version                 # 输出本地 CLI 版本（JSON；无需 daemon）
opentool version                   # 输出 CLI/daemon 版本及兼容性（JSON）

# 需要 sudo 权限
sudo opentool api-key create --name ci-runner  # 生成守护进程 API Key
sudo opentool api-key ls                       # 查看元数据和指纹
sudo opentool api-key reveal <key-ref>         # 显式显示一个密钥
sudo opentool api-key rm <key-ref>             # 按名称或指纹删除
```

`api-key ls` 默认隐藏密钥；如需显式列出完整密钥可追加 `--show-secrets`，
机器可读的元数据使用 `--json`。

当 daemon 不可用，或没有提供全部 CLI 生命周期命令要求的 API version 与
capabilities 时，`opentool version` 以状态码 `1` 退出；其 JSON 仍会包含本地
client 版本和兼容性诊断信息。

### Server 生命周期（`opentool server <子命令>`）

| 操作                  | 命令                                                                                                 |
|---------------------|----------------------------------------------------------------------------------------------------|
| 查看已注册 Server        | `opentool server ls [--json]`                                                                      |
| 从 `Opentoolfile` 构建 | `opentool server build -f ./Opentoolfile --name my-server -t 0.1.0`                               |
| 删除 Server             | `opentool server rm <serverId>`                                                                   |
| 注册 Hub Server          | `opentool pull namespace/name:version [--registry URL]`                                           |
| 导出 / 导入包            | `opentool server export <serverId\|namespace/name:version\|name[:version]> -o ./dist` · `opentool server import ./server.ots` |
| 修改别名                | `opentool server alias <serverId> <alias>`                                                         |

所有子命令都可追加 `--help` 查看完整参数说明。

Server version 不可变；如需其他版本，应重新注册、导入或构建，而不是修改已有
Server 的 tag。daemon 会检测本机平台、下载并校验精确 Artifact，只有 Server
完成本地注册后才报告
成功。顶层 `opentool push REF [FILE...]` 仍是需要认证的 Hub `.ots` 发布流程；旧的
daemon 端 `server push` 已删除。

**构建 / 导入 / 导出包格式说明**
- `-f/--file` 只会在同级目录查找 `Opentoolfile`，不会递归向下搜索。
- 构建会把 `.ots` 提交到 daemon 的 content-addressed Artifact Registry，并创建不可变的 Server reference。
- `.ots` 解压后只有 `build/` 与 `Opentoolfile.json`，不会生成额外的 `metadata.json`。
- `server export` 输出 `.ots`（而非 `.otpkg`），`server import` 也按同样结构读取。

### Tool 操作（`opentool tool <子命令>`）

| 操作                     | 命令                                                                              |
|------------------------|---------------------------------------------------------------------------------|
| 查看 Tool 实例             | `opentool tool ls --all` · `sudo opentool tool ls --with-api-keys`            |
| 直接运行 Server            | `opentool tool run <serverId\|namespace/name:version\|name[:version]> --host 127.0.0.1 --args '["--foo bar"]'` |
| 启动 / 停止                | `opentool tool start <toolId>` · `opentool tool stop <toolId>`                  |
| 调用函数                   | `opentool tool call <toolId> add --arguments '{"a":1,"b":2}' [--json]`          |
| 流式调用                   | `opentool tool stream-call <toolId> add [--json]`                               |
| 检查定义 / 重命名           | `opentool tool inspect <toolId> [--json]` · `opentool tool alias <toolId> calc-dev` |

若需同时查看 Tool 对应的 API Key，追加 `--with-api-keys` 并以 sudo 运行即可。CLI 会自动处理守护进程 API Key 的创建与复用，无需手动输入。Tool 子命令会实时转发守护进程的标准输出/错误，便于在终端中观察执行过程。

`server ls --json`、`tool ls --json` 和 `api-key ls --json` 使用顶层
`schemaVersion: 1` 包装，便于脚本稳定解析。

`--args` 为追加在 Opentoolfile `CMD` 后的 JSON 数组，不能包含 `--opentoolServerTag`、`--opentoolServerHost`、`--opentoolServerPort`、`--opentoolServerApiKeys`，这些参数由守护进程注入。

### 快捷命令

| 快捷命令                                                    | 等价完整命令                                                                                     |
|---------------------------------------------------------|--------------------------------------------------------------------------------------------|
| `opentool servers`                                      | `opentool server ls`                                                                       |
| `opentool run <serverId\|namespace/name:version\|name[:version]> [-H 127.0.0.1]` | `opentool tool run <serverId\|namespace/name:version\|name[:version]> --host 127.0.0.1` |
| `opentool ps [-a]`（`-a` ⇒ `--all`）                    | `opentool tool ls --all`                                                                 |
| `opentool stop <toolId>`                                | `opentool tool stop <toolId>`                                                              |
| `opentool rm <toolId>`                                  | `opentool tool rm <toolId>`                                                                |
| `opentool build -t my-server[:tag] [-f ./Opentoolfile]` | `opentool server build --file ./Opentoolfile --name my-server --tag <tag\|latest>` |
| `opentool pull namespace/name:version [--registry URL]` | `opentool server pull namespace/name:version [--registry URL]`                             |
| `opentool export <serverId\|namespace/name:version\|name[:version]> [--output ./dist]` | `opentool server export <serverId\|namespace/name:version\|name[:version]> --output ./dist` |
| `opentool import <file>`                                | `opentool server import <file>`                                                            |

CLI 会在内部展开成表格右侧的完整指令。

为兼容已有脚本，旧的 `apikey`、`rms`、`streamCall`、`load`、`--hostType`、
`--callId`、`--function`、`--opentoolfile` 以及 import 的 `--file` 写法仍可使用，
但不再出现在主要帮助中。

`run` 和 `export` 只有在 `name[:version]` 能唯一定位 Server 时才接受简写；如果多个
namespace 中存在同名同版本 Server，请使用 Server ID 或完整的
`namespace/name:version`。
