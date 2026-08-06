# Top-level Help Completion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make `opentool --help` enumerate every supported top-level management entry and shortcut in addition to registered commands.

**Architecture:** Add small immutable help metadata types to the existing command registry. `ManageCommand` and `ShortcutExpander` own their respective metadata, while `bin/opentool.dart` composes the sections and `CommandRegistry` renders a single help document without changing dispatch behavior.

**Tech Stack:** Dart 3.8+, `package:args`, `package:test`

## Global Constraints

- Do not change command parsing, shortcut expansion, or daemon request behavior.
- Keep nested Server and Tool details in `opentool server --help` and `opentool tool --help`.
- Show all 10 shortcuts: `servers`, `rms`, `run`, `ps`, `stop`, `rm`, `build`, `pull`, `export`, and `import`.
- Show both management entry forms: `-v, --version` and `apikey <subcommand>`.

---

### Task 1: Compose complete top-level help

**Files:**
- Modify: `lib/src/command.dart`
- Modify: `lib/src/manage_command.dart`
- Modify: `lib/src/shortcut_expander.dart`
- Modify: `bin/opentool.dart`
- Test: `test/command_registry_test.dart`
- Create: `test/opentool_help_test.dart`

**Interfaces:**
- Produces: `CommandHelpEntry(String usage, String description)`.
- Produces: `CommandHelpSection(String title, List<CommandHelpEntry> entries)`.
- Produces: `CommandRegistry({List<CommandHelpSection> additionalHelpSections, List<String> helpFooter})`.
- Produces: `String CommandRegistry.buildHelp()` for rendering and direct behavior testing.
- Consumes: `ManageCommand.helpSection` and `ShortcutExpander.helpSection` from `bin/opentool.dart`.
- Produces: one private Shortcut definition table from which both expansion dispatch and help metadata are derived.

- [x] **Step 1: Write the failing registry help test**

Add a test that constructs a registry with the real metadata providers and
asserts on the rendered help:

```dart
test('top-level help includes management entries and every shortcut', () {
  final registry = CommandRegistry(
    additionalHelpSections: const [
      ManageCommand.helpSection,
      ShortcutExpander.helpSection,
    ],
    helpFooter: const [
      'Run "opentool server --help" or "opentool tool --help" for subcommands.',
    ],
  )..register(_RecordingCommand());

  final help = registry.buildHelp();

  expect(help, contains('Commands:'));
  expect(help, contains('record'));
  expect(help, contains('Management:'));
  expect(help, contains('-v, --version'));
  expect(help, contains('apikey <subcommand>'));
  expect(help, contains('Shortcuts:'));
  for (final shortcut in [
    'servers', 'rms', 'run', 'ps', 'stop', 'rm',
    'build', 'pull', 'export', 'import',
  ]) {
    expect(help, contains(RegExp('^  ${RegExp.escape(shortcut)}(?:\\s|$)', multiLine: true)));
  }
  expect(help, contains('opentool server --help'));
  expect(help, contains('opentool tool --help'));
});
```

- [x] **Step 2: Run the focused test and verify RED**

Run: `dart test test/command_registry_test.dart`

Expected: compilation fails because `CommandHelpSection`, the metadata
providers, and `CommandRegistry.buildHelp()` do not exist.

- [x] **Step 3: Add immutable help metadata and registry rendering**

In `lib/src/command.dart`, add:

```dart
class CommandHelpEntry {
  final String usage;
  final String description;

  const CommandHelpEntry(this.usage, this.description);
}

class CommandHelpSection {
  final String title;
  final List<CommandHelpEntry> entries;

  const CommandHelpSection(this.title, this.entries);
}
```

Give `CommandRegistry` a constructor accepting immutable additional sections
and footer lines. Move the current output construction into `buildHelp()`,
render registered commands first, then every additional section, then usage
and footer. `_printHelp()` must write that same string to `stdout`.

- [x] **Step 4: Add component-owned metadata**

In `ManageCommand`, add a constant `helpSection` with:

```dart
static const helpSection = CommandHelpSection('Management', [
  CommandHelpEntry('-v, --version', 'Show daemon version'),
  CommandHelpEntry('apikey <subcommand>', 'Manage daemon API keys (sudo)'),
]);
```

In `ShortcutExpander`, add one definition table containing all 10 shortcut
usages, descriptions, and expansion handlers. Derive both `expand()` dispatch
and `helpSection` from the same table so supported behavior and help cannot
drift.

- [x] **Step 5: Compose help sections in the executable**

Construct the registry in `bin/opentool.dart` as:

```dart
final registry = CommandRegistry(
  additionalHelpSections: const [
    ManageCommand.helpSection,
    ShortcutExpander.helpSection,
  ],
  helpFooter: const [
    'Run "opentool server --help" or "opentool tool --help" for subcommands.',
  ],
)
  ..register(LoginCommand(hubContext))
  ..register(LogoutCommand(hubContext))
  ..register(WhoamiCommand(hubContext))
  ..register(SearchCommand(hubContext))
  ..register(PushCommand(hubContext))
  ..register(ServerCommand(daemonClient, registries: hubContext.registries))
  ..register(ToolCommand(daemonClient));
```

- [x] **Step 6: Run focused tests and verify GREEN**

Run: `dart test test/command_registry_test.dart`

Expected: all command registry tests pass.

- [x] **Step 7: Verify the executable help output**

Run:

```bash
dart test test/opentool_help_test.dart
dart compile exe bin/opentool.dart -o build/opentool
./build/opentool --help
```

Expected: the executable-level test and manual output include `Commands`,
`Management`, and `Shortcuts`; every entry from the global constraints appears
exactly once in its intended section.

- [x] **Step 8: Run full verification**

Run:

```bash
dart format --output=none --set-exit-if-changed lib test bin
dart analyze
dart test
dart compile exe bin/opentool.dart -o build/opentool
git diff --check
```

Expected: formatting is unchanged, analysis reports no issues, all tests pass,
the executable compiles, and the diff check exits successfully.

- [x] **Step 9: Commit the implementation**

```bash
git add bin/opentool.dart lib/src/command.dart lib/src/manage_command.dart \
  lib/src/shortcut_expander.dart test/command_registry_test.dart \
  test/opentool_help_test.dart \
  docs/superpowers/plans/2026-08-06-top-level-help.md
git commit -m "fix: complete top-level CLI help"
```
