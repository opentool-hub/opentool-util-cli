# OpenTool CLI

[English](README.md) | 中文

OpenTool的命令行工具，用于访问OpenTool Daemon服务，管理本地OpenTool Server

---

## 功能

- 管理本地OpenTool Server，包括list、rename、remove；
- 操作OpenTool Server，包括call、stop；
- 获取OpenTool Server的OpenTool JSON，并保存在当前目录
- 通过 sudo 管理守护进程 API Key（创建、查看、删除）

---

## 构建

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

### 管理命令

无需 `server`/`tool` 前缀即可使用的守护进程级别操作：

> **提示**：`login`、`whoami`、`logout` 依赖云端 Registry，目前尚未开放，因此暂时不可用。

```bash
opentool --help                    # 显示全局帮助
opentool --version                 # 输出守护进程版本（JSON）
opentool login hub.example/user    # 交互式登录（提示输入密码）
opentool whoami                    # 查看当前登录用户
opentool logout                    # 注销并清理本地会话

# 需要 sudo 权限
sudo opentool apikey create --name ci-runner   # 生成守护进程 API Key
sudo opentool apikey ls                        # 查看已创建的 API Key
sudo opentool apikey rm <apiKey>               # 删除指定的 API Key
```

### Server 生命周期（`opentool server <子命令>`）

| 操作                  | 命令                                                                                                 |
|---------------------|----------------------------------------------------------------------------------------------------|
| 查看已注册 Server        | `opentool server ls`                                                                               |
| 从 `Opentoolfile` 构建 | `opentool server build --opentoolfile ./Opentoolfile --name my-server --tag 0.1.0`                 |
| 删除或重新打 tag          | `opentool server rm <serverId>` · `opentool server tag <serverId> <tag>`                           |
| 拉取 / 推送 Server      | `opentool server pull repo/name[:tag]` · `opentool server push <serverId>`                         |
| 导出 / 导入包            | `opentool server export <serverId\|name[:tag]> --output ./dist` · `opentool server import --file ./server.ots` |
| 修改别名                | `opentool server alias <serverId> <alias>`                                                         |

所有子命令都可追加 `--help` 查看完整参数说明。

> **注意**：`server pull` 与 `server push` 同样需要云端 Registry 支持，在服务上线前暂时无法使用。

**构建 / 导入 / 导出包格式说明**
- `--opentoolfile` 只会在同级目录查找 `Opentoolfile`，不会递归向下搜索。
- 构建会在 `~/.opentool/servers/` 下生成单个 `.ots`（如 `~/.opentool/servers/my-server-<id>.ots`），不会创建 `{repo}/{name}/{tag}` 级联目录。
- `.ots` 解压后只有 `build/` 与 `Opentoolfile.json`，不会生成额外的 `metadata.json`。
- `server export` 输出 `.ots`（而非 `.otpkg`），`server import` 也按同样结构读取。

### Tool 操作（`opentool tool <子命令>`）

| 操作                     | 命令                                                                              |
|------------------------|---------------------------------------------------------------------------------|
| 查看 Tool 实例             | `opentool tool ls --all 1` · `sudo opentool tool ls --withApiKeys 1`            |
| 直接运行 Server            | `opentool tool run <serverId\|name[:tag]> --hostType 127.0.0.1 --args '["--foo bar"]'` |
| 启动 / 停止                | `opentool tool start <toolId>` · `opentool tool stop <toolId>`                  |
| 调用函数                   | `opentool tool call <toolId> --function add --arguments '{"a":1,"b":2}'`        |
| 流式调用                   | `opentool tool streamCall <toolId> --function add`                              |
| 读取 opentool JSON / 重命名 | `opentool tool load <toolId>` · `opentool tool alias <toolId> --alias calc-dev` |

若需同时查看 Tool 对应的 API Key，追加 `--withApiKeys 1` 并以 sudo 运行即可。CLI 会自动处理守护进程 API Key 的创建与复用，无需手动输入。Tool 子命令会实时转发守护进程的标准输出/错误，便于在终端中观察执行过程。

`--args` 为追加在 Opentoolfile `CMD` 后的 JSON 数组，不能包含 `--opentoolServerTag`、`--opentoolServerHost`、`--opentoolServerPort`、`--opentoolServerApiKeys`，这些参数由守护进程注入。

### 快捷命令

| 快捷命令                                                    | 等价完整命令                                                                                     |
|---------------------------------------------------------|--------------------------------------------------------------------------------------------|
| `opentool servers`                                      | `opentool server ls`                                                                       |
| `opentool rms <serverId>`                               | `opentool server rm <serverId>`                                                            |
| `opentool run <serverId\|name[:tag]> [-h 127.0.0.1]`    | `opentool tool run <serverId\|name[:tag]> --hostType 127.0.0.1`                            |
| `opentool ps [-a]`（`-a` ⇒ `--all 1`）                    | `opentool tool ls --all 1`                                                                 |
| `opentool stop <toolId>`                                | `opentool tool stop <toolId>`                                                              |
| `opentool rm <toolId>`                                  | `opentool tool rm <toolId>`                                                                |
| `opentool build -t my-server[:tag] [-f ./Opentoolfile]` | `opentool server build --opentoolfile ./Opentoolfile --name my-server --tag <tag\|latest>` |
| `opentool pull repo/name[:tag]`                         | `opentool server pull repo/name[:tag]`                                                     |
| `opentool push <serverId>`                              | `opentool server push <serverId>`                                                          |
| `opentool export <serverId\|name[:tag]> [--output ./dist]` | `opentool server export <serverId\|name[:tag]> --output ./dist`                              |
| `opentool import <file>`                                | `opentool server import --file <file>`                                                     |

CLI 会在内部展开成表格右侧的完整指令。
