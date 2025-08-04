# OpenTool CLI

English | [中文](README-zh_CN.md)

A command-line interface (CLI) to access the OpenTool Daemon Server for managing native OpenTool Servers.

---

## Features

* Manage local OpenTool Servers, including listing, renaming, and removing
* Operate OpenTool Servers, including calling and stopping
* Retrieve OpenTool JSON description files and save them to the current directory

---

## Build

### macOS / Linux:

```bash
dart compile exe bin/opentool_cli.dart -o build/opentool
chmod +x build/opentool
./build/opentool --help
```

### Windows:

```bash
dart compile exe bin/opentool_cli.dart -o build/opentool.exe
build\opentool.exe --help
```

---

## 🚀 Usage

### Show Help:

```bash
opentool --help
```

### List All Registered OpenTool Servers:

```bash
opentool list
```

### Rename an OpenTool Server:

```bash
opentool rename --id <Server ID> --name "My Server 1"
```

### Call a Tool:

```bash
opentool call --id <Server ID> --callId call001 --functionName add --arguments '{"a": 1, "b": 2}'
```

### Download OpenTool Description File:

```bash
opentool load --id <Server ID>
```

### Stop a Running OpenTool Server Process:

```bash
opentool stop --id <Server ID>
```

### Remove a Registered OpenTool Server Instance:

```bash
opentool rm --id <Server ID>
```

