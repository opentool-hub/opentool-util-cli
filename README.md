# OpenTool CLI

English | [中文](README-zh_CN.md)

A command-line interface for publishing tools to OpenTool Hub and managing
native OpenTool Servers through OpenTool Daemon.

---

## Features

- Browser-assisted Hub login with registry-scoped credentials
- Search and publish single- or multi-platform `.ots` artifacts
- Manage local OpenTool Servers and Tool instances through the daemon
- Issue and revoke daemon API keys (sudo protected)

---

## Install

Use Dart 3.13 or later and add the [pub cache bin directory](https://dart.dev/tools/pub/cmd/pub-global#running-a-script-from-your-path) to your `PATH`.

```sh
dart pub global activate opentool_cli
opentool --version
```

The CLI reports its own version without a running daemon. Start OpenTool Daemon separately to manage local servers, then run `opentool version --json` to check compatibility.

## Build

Resolve the dependencies before compiling. This also refreshes an existing
checkout after `pubspec.yaml` changes:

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

## 🚀 Usage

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

# Register an exact published version through the local daemon
opentool pull litevar/file:1.2.3
opentool pull litevar/file:1.2.3 --registry https://www.opentool-hub.com
```

`login`, `search`, and `push` access Hub directly and do not require a running
daemon. `pull` registers the resolved artifact in the local runtime, so this
CLI requires OpenTool Daemon 0.5.2 with API version 2 and the
`artifactRegistryV2`, `buildSseTerminalV1`, `pullSseV1`, `startToolTerminalV1`, and
`toolMaterializationV1` capabilities. The daemon can run standalone; AgentOS
is not required for CLI lifecycle commands. Pull progress uses `resolving`,
`downloading`, `verifying`, `registering`, and `ready` stages.

`opentool tool start` follows the daemon 0.5 terminal protocol directly: the
command completes only after `DONE`, and `ERROR` or a stream that closes before
a terminal event produces a non-zero exit status. Startup stdout and stderr are
forwarded while the CLI waits for the terminal event.

The default registry is `https://www.opentool-hub.com`. Registry selection
uses this priority: command argument or `--registry`, `OPENTOOL_REGISTRY`,
the current registry in the user config, then the default. HTTP is accepted
only for loopback development registries.

`push` accepts either an exact `NAMESPACE/TOOL:SEMVER` reference or a short
`TOOL:SEMVER` reference. For a short reference, the CLI automatically uses the
only active publisher namespace of the logged-in user. If several namespaces
are active, specify one in the reference or with `--namespace`; if none are
active, push fails before inspecting artifacts. An explicit namespace must be
an active membership. If the Tool does not exist, the CLI creates it with
default display metadata before continuing the upload and publish flow. Every `.ots` must contain the single root
`Opentoolfile.json` contract and a real, safe entrypoint. Published versions
are append-only: existing platforms are immutable, while new platforms may be
added. A declared manifest `abi` takes precedence; legacy Linux artifacts
without it always default to `glibc`, and other systems default to `native`.
When file paths are omitted, the CLI finds `<tool>/server.json`
from the current directory, locations near the executable, or the Server bundle
specified by `OPENTOOL_SERVER_DIR`, then uploads every platform artifact that
exists. Explicit `.ots` paths remain supported. Useful push options include `--release-notes`,
`--release-notes-file`, `--namespace`, the deprecated `--linux-abi`, `--draft`,
`--max-concurrent 1..8`, `--quiet`, and `--json`.

Command results go to stdout and diagnostic logs, progress, and errors go to stderr, including when logging is enabled. `--json`
emits one `{ "schemaVersion": 1, ... }` document on stdout. Stable exit codes
are: `0` success, `2` input/local artifact, `3` authentication, `4`
publisher access, `5` immutable/state conflict, `6` server artifact
verification, and `7` temporary Hub/OSS/network failure.

### Daemon management

```bash
opentool --version                 # show the local CLI version (JSON; no daemon required)
opentool version                   # show CLI/daemon versions and compatibility (JSON)

# requires sudo privileges
sudo opentool api-key create --name ci-runner  # create daemon API key
sudo opentool api-key ls                       # list metadata and fingerprints
sudo opentool api-key reveal <key-ref>         # explicitly reveal one secret
sudo opentool api-key rm <key-ref>              # delete by name or fingerprint
```

`api-key ls` hides secrets by default. Add `--show-secrets` for an explicit
full-key listing, or `--json` for stable machine-readable metadata.

`opentool version` exits with status `1` when the daemon is unavailable or
does not provide the API version and capabilities required by all CLI
lifecycle commands. Its JSON output still includes the local client version
and diagnostic compatibility details.

### Server lifecycle (`opentool server <subcommand>`)

| Action                       | Command                                                                                            |
|------------------------------|----------------------------------------------------------------------------------------------------|
| List registered servers      | `opentool server ls [--json]`                                                                      |
| Build from `Opentoolfile`    | `opentool server build -f ./Opentoolfile --name my-server -t 0.1.0`                               |
| Remove a Server              | `opentool server rm <serverId>`                                                                   |
| Register a Hub Server        | `opentool pull namespace/name:version [--registry URL]`                                           |
| Export / import bundles      | `opentool server export <serverId\|namespace/name:version\|name[:version]> -o ./dist` · `opentool server import ./server.ots` |
| Update alias                 | `opentool server alias <serverId> <alias>`                                                         |

Append `--help` after any subcommand for argument details.

Server versions are immutable; register, import, or build a different version
instead of retagging an existing Server. The daemon only pulls public Hub
artifacts. It detects the local platform,
downloads and verifies the exact artifact, and reports success only after the
Server is registered locally. Top-level `opentool push REF [FILE...]` remains
the authenticated Hub publishing flow; there is no legacy daemon-side
`server push` command.

**Build / import / export bundle format**
- Place `Opentoolfile` in the same directory you pass to `-f/--file`; no recursive search is performed.
- Builds commit the `.ots` to the daemon's content-addressed Artifact Registry and create an immutable Server reference.
- The `.ots` contains `build/` output plus `Opentoolfile.json`; there is no separate `metadata.json`.
- `server export` writes a `.ots` file (not `.otpkg`); `server import` expects the same layout.

### Tool operations (`opentool tool <subcommand>`)

| Action                      | Command                                                                         |
|-----------------------------|---------------------------------------------------------------------------------|
| List tool instances         | `opentool tool ls --all` · `sudo opentool tool ls --with-api-keys`            |
| Run a server as tool        | `opentool tool run <serverId\|namespace/name:version\|name[:version]> --host 127.0.0.1 --args '["--foo bar"]'` |
| Start / stop                | `opentool tool start <toolId>` · `opentool tool stop <toolId>`                  |
| Call                        | `opentool tool call <toolId> add --arguments '{"a":1,"b":2}' [--json]`          |
| Stream call                 | `opentool tool stream-call <toolId> add [--json]`                               |
| Inspect / rename            | `opentool tool inspect <toolId> [--json]` · `opentool tool alias <toolId> calc-dev` |

Add `--with-api-keys` (requires sudo) to display the daemon-issued API key for each tool. The CLI acquires/manages the daemon API key automatically—no manual token handling needed. These commands stream daemon stdout/stderr so you can observe progress live.

The `server ls --json`, `tool ls --json`, and `api-key ls --json` outputs use
a top-level `schemaVersion: 1` envelope for scripting.

`--args` is a JSON array appended after the Opentoolfile `CMD`. It must not include `--opentoolServerTag`, `--opentoolServerHost`, `--opentoolServerPort`, or `--opentoolServerApiKeys` because the daemon injects them.

### Shortcuts

| Shortcut                                                | Equivalent                                                                                 |
|---------------------------------------------------------|--------------------------------------------------------------------------------------------|
| `opentool servers`                                      | `opentool server ls`                                                                       |
| `opentool run <serverId\|namespace/name:version\|name[:version]> [-H 127.0.0.1]` | `opentool tool run <serverId\|namespace/name:version\|name[:version]> --host 127.0.0.1` |
| `opentool ps [-a]` (`-a` ⇒ `--all`)                   | `opentool tool ls --all`                                                                 |
| `opentool stop <toolId>`                                | `opentool tool stop <toolId>`                                                              |
| `opentool rm <toolId>`                                  | `opentool tool rm <toolId>`                                                                |
| `opentool build -t my-server[:tag] [-f ./Opentoolfile]` | `opentool server build --file ./Opentoolfile --name my-server --tag <tag\|latest>` |
| `opentool pull namespace/name:version [--registry URL]` | `opentool server pull namespace/name:version [--registry URL]`                             |
| `opentool export <serverId\|namespace/name:version\|name[:version]> [--output ./dist]` | `opentool server export <serverId\|namespace/name:version\|name[:version]> --output ./dist` |
| `opentool import <file>`                                | `opentool server import <file>`                                                            |

They expand internally to the full commands above.

For compatibility, the previous `apikey`, `rms`, `streamCall`, `load`,
`--hostType`, `--callId`, `--function`, `--opentoolfile`, and import
`--file` spellings remain accepted but are hidden from primary help.

For `run` and `export`, a short `name[:version]` reference is accepted only
when it identifies one Server. Use a Server ID or exact
`namespace/name:version` when multiple namespaces contain the same name and
version.
