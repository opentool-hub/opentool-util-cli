import 'command.dart';
import 'server_command.dart';
import 'tool_command.dart';

typedef _ShortcutExpansion = List<String> Function(List<String> args);

class _ShortcutDefinition {
  final CommandHelpEntry helpEntry;
  final _ShortcutExpansion expand;

  const _ShortcutDefinition(this.helpEntry, this.expand);

  String get name => helpEntry.usage.split(' ').first;
}

/// ```
/// opentool servers           -> opentool server ls
/// opentool rms <serverId>    -> opentool server rm <serverId>
/// opentool run <serverId>    -> opentool tool run <serverId> [--hostType]
/// opentool ps [-a]           -> opentool tool ls [--all 1]
/// opentool stop <toolId>     -> opentool tool stop <toolId>
/// opentool rm <toolId>       -> opentool tool rm <toolId>
/// opentool build [-f|-t ...] -> opentool server build --opentoolfile --name --tag
/// opentool pull namespace/name:version -> opentool server pull namespace/name:version
/// opentool push REF FILE...  -> Hub publish flow (not expanded)
/// opentool export <serverId|namespace/name:version|name[:version]>
///   -> opentool server export <reference> [--output]
/// opentool import <file>     -> opentool server import --file <file>
/// ```

class ShortcutExpander {
  static const _defaultOpentoolfile = './Opentoolfile';
  static final _definitions = [
    _ShortcutDefinition(
      const CommandHelpEntry('servers', 'List Servers (server ls)'),
      (args) =>
          _prepend([CommandName.server, ServerCommandName.list], args.skip(1)),
    ),
    _ShortcutDefinition(
      const CommandHelpEntry('rms <serverId>', 'Remove a Server (server rm)'),
      (args) => _prepend([
        CommandName.server,
        ServerCommandName.remove,
      ], args.skip(1)),
    ),
    const _ShortcutDefinition(
      CommandHelpEntry(
        'run <serverRef> [-h <host>]',
        'Run a Server as a Tool (tool run)',
      ),
      _expandRun,
    ),
    const _ShortcutDefinition(
      CommandHelpEntry('ps [-a]', 'List Tool instances (tool ls)'),
      _expandPs,
    ),
    _ShortcutDefinition(
      const CommandHelpEntry('stop <toolId>', 'Stop a Tool (tool stop)'),
      (args) =>
          _prepend([CommandName.tool, ToolCommandName.stop], args.skip(1)),
    ),
    _ShortcutDefinition(
      const CommandHelpEntry('rm <toolId>', 'Remove a Tool (tool rm)'),
      (args) =>
          _prepend([CommandName.tool, ToolCommandName.remove], args.skip(1)),
    ),
    const _ShortcutDefinition(
      CommandHelpEntry(
        'build [-f <file>] -t <name[:version]>',
        'Build a Server (server build)',
      ),
      _expandBuild,
    ),
    _ShortcutDefinition(
      const CommandHelpEntry(
        'pull <namespace/name:version>',
        'Pull a Server (server pull)',
      ),
      (args) =>
          _prepend([CommandName.server, ServerCommandName.pull], args.skip(1)),
    ),
    _ShortcutDefinition(
      const CommandHelpEntry(
        'export <serverRef> [--output <path>]',
        'Export a Server (server export)',
      ),
      (args) => _prepend([
        CommandName.server,
        ServerCommandName.export,
      ], args.skip(1)),
    ),
    const _ShortcutDefinition(
      CommandHelpEntry('import <file>', 'Import a Server (server import)'),
      _expandImport,
    ),
  ];
  static final _definitionsByName = {
    for (final definition in _definitions) definition.name: definition,
  };
  static final helpSection = CommandHelpSection('Shortcuts', [
    for (final definition in _definitions) definition.helpEntry,
  ]);

  static List<String> expand(List<String> args) {
    if (args.isEmpty) return args;
    return _definitionsByName[args.first]?.expand(args) ?? args;
  }

  static List<String> _expandRun(List<String> args) {
    final rest = <String>[];
    String? hostType;

    for (var i = 1; i < args.length; i++) {
      final arg = args[i];
      if (_isOption(arg, '-h', '--hostType')) {
        final value = _readValue(args, i);
        if (value.value != null) {
          hostType = value.value;
        }
        if (value.consumedNext) {
          i++;
        }
      } else {
        rest.add(arg);
      }
    }

    final rewritten = [CommandName.tool, ToolCommandName.run];
    if (hostType != null) {
      rewritten.addAll(['--hostType', hostType]);
    }
    rewritten.addAll(rest);
    return rewritten;
  }

  static List<String> _expandPs(List<String> args) {
    final rest = <String>[];
    var showAll = false;

    for (var i = 1; i < args.length; i++) {
      final arg = args[i];
      if (arg == '-a' || arg == '--all') {
        showAll = true;
      } else {
        rest.add(arg);
      }
    }

    final rewritten = [CommandName.tool, ToolCommandName.list];
    if (showAll) {
      rewritten.addAll(['--all', '1']);
    }
    rewritten.addAll(rest);
    return rewritten;
  }

  static List<String> _expandBuild(List<String> args) {
    String? file;
    String? tagSpec;
    final rest = <String>[];

    for (var i = 1; i < args.length; i++) {
      final arg = args[i];
      if (_isOption(arg, '-f', '--file')) {
        final value = _readValue(args, i);
        if (value.value != null) {
          file = value.value;
        }
        if (value.consumedNext) {
          i++;
        }
      } else if (_isOption(arg, '-t', '--tag')) {
        final value = _readValue(args, i);
        if (value.value != null) {
          tagSpec = value.value;
        }
        if (value.consumedNext) {
          i++;
        }
      } else {
        rest.add(arg);
      }
    }

    if (tagSpec == null) {
      return _prepend([
        CommandName.server,
        ServerCommandName.build,
      ], args.skip(1));
    }

    final rewritten = [CommandName.server, ServerCommandName.build];

    final parts = tagSpec.split(':');
    final name = parts.first;
    final tag = parts.length > 1 ? parts.last : 'latest';

    rewritten
      ..addAll(['--opentoolfile', file ?? _defaultOpentoolfile])
      ..addAll(['--name', name])
      ..addAll(['--tag', tag])
      ..addAll(rest);
    return rewritten;
  }

  static List<String> _expandImport(List<String> args) {
    final rest = args.skip(1).toList();
    final hasHelp = rest.any((arg) => arg == '-h' || arg == '--help');
    if (hasHelp) {
      return _prepend([CommandName.server, ServerCommandName.import], rest);
    }

    final hasFileOption = rest.any(
      (arg) => arg == '--file' || arg.startsWith('--file='),
    );
    if (hasFileOption) {
      return _prepend([CommandName.server, ServerCommandName.import], rest);
    }

    String? file;
    final passthrough = <String>[];

    for (final arg in rest) {
      if (file == null && !arg.startsWith('-')) {
        file = arg;
      } else {
        passthrough.add(arg);
      }
    }

    final rewritten = [CommandName.server, ServerCommandName.import];
    if (file != null) {
      rewritten
        ..add('--file')
        ..add(file);
    }
    rewritten.addAll(passthrough);
    return rewritten;
  }

  static List<String> _prepend(List<String> prefix, Iterable<String> rest) {
    return [...prefix, ...rest];
  }

  static bool _isOption(String arg, String shortOpt, String longOpt) {
    return arg == shortOpt ||
        arg == longOpt ||
        (shortOpt.length == 2 &&
            arg.startsWith(shortOpt) &&
            arg.length > 2 &&
            !arg.startsWith('--')) ||
        arg.startsWith('$longOpt=');
  }

  static _ValueResult _readValue(List<String> args, int index) {
    final arg = args[index];

    if (arg.contains('=')) {
      return _ValueResult(arg.substring(arg.indexOf('=') + 1), false);
    }

    if (arg.length > 2 && arg.startsWith('-') && !arg.startsWith('--')) {
      return _ValueResult(arg.substring(2), false);
    }

    if (index + 1 < args.length) {
      return _ValueResult(args[index + 1], true);
    }
    return const _ValueResult(null, false);
  }
}

class _ValueResult {
  final String? value;
  final bool consumedNext;

  const _ValueResult(this.value, this.consumedNext);
}
