## 0.5.4

- Install the `opentool` command with `dart pub global activate opentool_cli`.
- Use the public OpenTool Daemon 0.5.4 and OpenTool Dart SDK 3.0.1 packages.
- Report upload response timeouts consistently for presigned URLs and OSS.
- Reject duplicate ZIP entries when inspecting OTS artifacts.
- Include the MIT license.

## 0.5.3

- Keep enabled diagnostic logging on stderr so JSON stdout remains parseable.
- Display the numeric RPC code returned by the daemon for failed tool calls.

## 0.5.2

- Require the terminal Build SSE contract, wait for its terminal event, and
  print the failed command alongside its exit code and bounded diagnostics
- Standardize Server, Tool, and management daemon failures with stable codes,
  actionable details, and non-zero exit status instead of uncaught exceptions
- Prefer a declared `.ots` manifest ABI, default legacy Linux manifests to
  `glibc`, and validate `glibc`, `musl`, and `native` against the artifact OS
- Print daemon `BUILD_COMMAND_FAILED` exit codes and stderr/stdout diagnostics
  instead of a generic HTTP 500 message

## 0.5.0

- adopt daemon 0.5 terminal Tool start, detailed Server deletion, and public
  structured errors
- make `opentool --version` report the embedded CLI version without requiring
  a daemon connection
- add `opentool version` for combined CLI/daemon version and compatibility
  diagnostics

## 0.4.0

- infer the publisher namespace for short `TOOL:VERSION` push references when
  the logged-in user has exactly one active membership
- add `push --namespace`, reject ambiguous or unauthorized namespaces early,
  and preserve explicit `NAMESPACE/TOOL:VERSION` references
- require the canonical OpenTool Daemon 0.4 API and capability contract
- remove mutable Server tag operations and use immutable Server versions
- use canonical `namespace/name:version` Server and Tool identities
- adopt Pull `registering`/`ready` stages and the `onPullError` callback
- return non-zero status for resolution/runtime failures and preserve stable
  daemon error codes and messages
- use a local daemon path override while daemon 0.4.0 is unpublished

## 0.3.0

- install exact published Hub versions through OpenTool Daemon with `opentool pull`
- report resolving, downloading, verifying, importing, and installed stages
- adopt daemon 0.3.0 Tool identity and stable pull error contracts
- remove the legacy daemon-side Hub push flow

## 0.2.0

- add browser-assisted Hub login, logout, and whoami
- add public Hub search with table and stable JSON output
- add strict `.ots` inspection and multi-platform Hub push
- create missing Hub Tools automatically during the first push
- discover platform artifacts from `server.json` when push paths are omitted
- add resumable idempotency state, presigned PUT, and Aliyun OSS STS uploads
- add registry-scoped secure credentials and stable Hub exit codes

## 0.1.1

- use embedded server metadata for tool list

## 0.1.0

- Initial version.
