## Unreleased

- infer the publisher namespace for short `TOOL:VERSION` push references when
  the logged-in user has exactly one active membership
- add `push --namespace`, reject ambiguous or unauthorized namespaces early,
  and preserve explicit `NAMESPACE/TOOL:VERSION` references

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
