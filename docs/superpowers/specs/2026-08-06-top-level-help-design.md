# Top-level Help Completion Design

## Problem

`opentool --help` currently lists only commands registered with
`CommandRegistry`. The executable also accepts daemon management entries and
top-level shortcuts, but those are handled before registry dispatch and are
therefore absent from help output.

## Scope

Complete the top-level help without changing command parsing or execution.
Keep nested `server` and `tool` subcommands in their existing dedicated help
pages.

The top-level output will contain:

1. `Commands`: the existing registered Hub, Server, and Tool commands.
2. `Management`: `-v, --version` and `apikey <subcommand>`.
3. `Shortcuts`: `servers`, `rms`, `run`, `ps`, `stop`, `rm`, `build`, `pull`,
   `export`, and `import`, each with a concise expansion-oriented description.
4. A footer directing users to `opentool server --help` and
   `opentool tool --help` for nested command details.

## Design

Help metadata remains owned by the component that owns the behavior:

- `ManageCommand` exposes its top-level management help entries.
- `ShortcutExpander` exposes its shortcut help entries.
- `CommandRegistry` accepts optional additional help sections and renders them
  after registered commands.
- `bin/opentool.dart` composes these sections when creating the registry.

Additional entries are display metadata only. They are not registered as
commands, so dispatch behavior and argument parsing remain unchanged.

## Error Handling

There is no new runtime failure path. Existing parse errors continue to print
the same complete help output and exit with status 2.

## Testing

Add a `CommandRegistry` test that captures top-level help and verifies:

- registered commands remain present;
- management entries appear under their own section;
- every supported shortcut appears under its own section;
- the nested-help footer is present;
- requesting help does not dispatch a command.

Run formatting, static analysis, the full Dart test suite, executable
compilation, and `git diff --check` before completion.
