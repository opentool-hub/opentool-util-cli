import 'command.dart';
import 'server_command.dart';
import 'tool_command.dart';

/// ```
/// opentool servers           -> opentool server ls
/// opentool rms <serverId>    -> opentool server rm <serverId>
/// opentool run <serverId>    -> opentool tool run <serverId> [--hostType]
/// opentool ps [-a]           -> opentool tool ls [--all 1]
/// opentool stop <toolId>     -> opentool tool stop <toolId>
/// opentool rm <toolId>       -> opentool tool rm <toolId>
/// opentool build [-f|-t ...] -> opentool server build --opentoolfile --name --tag
/// opentool pull name[:tag]   -> opentool server pull name[:tag]
/// opentool push <serverId>   -> opentool server push <serverId>
/// ```

class ShortcutExpander {
  static const _defaultOpentoolfile = './Opentoolfile';

  static List<String> expand(List<String> args) {
    if (args.isEmpty) return args;

    switch (args.first) {
      case 'servers':
        return _prepend([
          CommandName.server,
          ServerCommandName.list,
        ], args.skip(1));
      case 'rms':
        return _prepend([
          CommandName.server,
          ServerCommandName.remove,
        ], args.skip(1));
      case 'run':
        return _expandRun(args);
      case 'ps':
        return _expandPs(args);
      case 'stop':
        return _prepend([CommandName.tool, ToolCommandName.stop], args.skip(1));
      case 'rm':
        return _prepend([
          CommandName.tool,
          ToolCommandName.remove,
        ], args.skip(1));
      case 'build':
        return _expandBuild(args);
      case 'pull':
        return _prepend([
          CommandName.server,
          ServerCommandName.pull,
        ], args.skip(1));
      case 'push':
        return _prepend([
          CommandName.server,
          ServerCommandName.push,
        ], args.skip(1));
      default:
        return args;
    }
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
