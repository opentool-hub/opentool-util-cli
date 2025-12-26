# OpenTool CLI

English | [中文](README-zh_CN.md)

A command-line interface (CLI) to access the OpenTool Daemon Server for managing native OpenTool Servers.

---

## Features

* Manage local OpenTool Servers, including listing, renaming, and removing
* Operate OpenTool Servers, including calling and stopping
* Retrieve OpenTool JSON description files and save them to the current directory
* Issue and revoke daemon API keys (sudo protected)

---

## Build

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

## 🚀 Usage

### Manage commands

Use these without specifying `server` or `tool` to access daemon-level workflows.

> **Heads-up**: `login`, `whoami`, and `logout` depend on the hosted registry service, which is not yet available. These commands currently return errors until the cloud backend ships.

```bash
opentool --help                    # show global help
opentool --version                 # fetch daemon version (JSON)
opentool login hub.example/user    # interactive login (password prompt)
opentool whoami                    # print current authenticated user
opentool logout                    # revoke stored session

# requires sudo privileges
sudo opentool apikey create --name ci-runner   # create daemon API key
sudo opentool apikey ls                        # list API keys with metadata
sudo opentool apikey rm <apiKey>               # delete specific API key
```

### Server lifecycle (`opentool server <subcommand>`)

| Action                       | Command                                                                                            |
|------------------------------|----------------------------------------------------------------------------------------------------|
| List registered servers      | `opentool server ls`                                                                               |
| Build from `Opentoolfile`    | `opentool server build --opentoolfile ./Opentoolfile --name my-server --tag 0.1.0`                 |
| Remove or retag              | `opentool server rm <serverId>` · `opentool server tag <serverId> <tag>`                           |
| Pull / push registry servers | `opentool server pull repo/name[:tag]` · `opentool server push <serverId>`                         |
| Export / import bundles      | `opentool server export <serverId\|name[:tag]> --output ./dist` · `opentool server import --file ./server.ots` |
| Update alias                 | `opentool server alias <serverId> <alias>`                                                         |

Append `--help` after any subcommand for argument details.

> **Note**: `server pull` and `server push` also require the upcoming cloud registry backend and are temporarily unavailable.

**Build / import / export bundle format**
- Place `Opentoolfile` in the same directory you pass to `--opentoolfile`; no recursive search is performed.
- Builds create a single `.ots` under `~/.opentool/servers/` (e.g., `~/.opentool/servers/my-server-<id>.ots`), not a nested `{repo}/{name}/{tag}` folder.
- The `.ots` contains `build/` output plus `Opentoolfile.json`; there is no separate `metadata.json`.
- `server export` writes a `.ots` file (not `.otpkg`); `server import` expects the same layout.

### Tool operations (`opentool tool <subcommand>`)

| Action                      | Command                                                                         |
|-----------------------------|---------------------------------------------------------------------------------|
| List tool instances         | `opentool tool ls --all 1` · `sudo opentool tool ls --withApiKeys 1`            |
| Run a server as tool        | `opentool tool run <serverId\|name[:tag]> --hostType 127.0.0.1 --args '["--foo bar"]'` |
| Start / stop                | `opentool tool start <toolId>` · `opentool tool stop <toolId>`                  |
| Call                        | `opentool tool call <toolId> --function add --arguments '{"a":1,"b":2}'`        |
| Stream call                 | `opentool tool streamCall <toolId> --function add`                              |
| Load opentool JSON / rename | `opentool tool load <toolId>` · `opentool tool alias <toolId> --alias calc-dev` |

Add `--withApiKeys 1` (requires sudo) to display the daemon-issued API key for each tool. The CLI acquires/manages the daemon API key automatically—no manual token handling needed. These commands stream daemon stdout/stderr so you can observe progress live.

`--args` is a JSON array appended after the Opentoolfile `CMD`. It must not include `--opentoolServerTag`, `--opentoolServerHost`, `--opentoolServerPort`, or `--opentoolServerApiKeys` because the daemon injects them.

### Shortcuts

| Shortcut                                                | Equivalent                                                                                 |
|---------------------------------------------------------|--------------------------------------------------------------------------------------------|
| `opentool servers`                                      | `opentool server ls`                                                                       |
| `opentool rms <serverId>`                               | `opentool server rm <serverId>`                                                            |
| `opentool run <serverId\|name[:tag]> [-h 127.0.0.1]`    | `opentool tool run <serverId\|name[:tag]> --hostType 127.0.0.1`                            |
| `opentool ps [-a]` (`-a` ⇒ `--all 1`)                   | `opentool tool ls --all 1`                                                                 |
| `opentool stop <toolId>`                                | `opentool tool stop <toolId>`                                                              |
| `opentool rm <toolId>`                                  | `opentool tool rm <toolId>`                                                                |
| `opentool build -t my-server[:tag] [-f ./Opentoolfile]` | `opentool server build --opentoolfile ./Opentoolfile --name my-server --tag <tag\|latest>` |
| `opentool pull repo/name[:tag]`                         | `opentool server pull repo/name[:tag]`                                                     |
| `opentool push <serverId>`                              | `opentool server push <serverId>`                                                          |
| `opentool export <serverId\|name[:tag]> [--output ./dist]` | `opentool server export <serverId\|name[:tag]> --output ./dist`                              |
| `opentool import <file>`                                | `opentool server import --file <file>`                                                     |

They expand internally to the full commands above.
