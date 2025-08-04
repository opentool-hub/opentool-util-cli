# OpenTool CLI

[English](README.md) | 中文

OpenTool的命令行工具，用于访问OpenTool Daemon服务，管理本地OpenTool Server

---

## 功能

- 管理本地OpenTool Server，包括list、rename、remove；
- 操作OpenTool Server，包括call、stop；
- 获取OpenTool Server的OpenTool JSON，并保存在当前目录

---

## 构建

### macOS / Linux:
```bash
dart compile exe bin/opentool_cli.dart -o build/opentool
chmod +x build/opentool
./build/opentool --help
```

### Windows:
```bash
dart compile exe bin/opentool_cli.dart -o build/opentool.exe
build\opentool.exe --help```
```

---

## 使用

### 查看帮助：

```bash
opentool --help
```

### 显示所有已注册的OpenTool Server：

```bash
opentool list
```

### 重命名OpenTool Server:

```bash
opentool rename --id <Server ID> --name "My Server 1"
```

### 调用工具:

```bash
opentool call --id <Server ID> --callId call001 --functionName add --arguments '{"a": 1, "b": 2}'
```

### 下载OpenTool描述文件:

```bash
opentool load --id <Server ID>
```

### 停止OpenTool Server的进程:

```bash
opentool stop --id <Server ID>
```

### 删除OpenTool Server的实例:

```bash
opentool rm --id <Server ID>
```

