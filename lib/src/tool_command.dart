import 'dart:convert';
import 'dart:io';
import 'package:args/args.dart';
import 'package:dio/dio.dart';
import 'package:logging/logging.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:unique_id_dart/unique_id_dart.dart';
import 'package:opentool_dart/opentool_client.dart';
import 'command.dart';
import 'daemon_compatibility.dart';
import 'daemon_error.dart';
import 'server_reference_resolver.dart';
import 'util/logger.dart';
import 'util/sudo_helper.dart';

class ToolCommandName {
  static const String list = 'ls';
  static const String run = 'run';
  static const String start = 'start';
  static const String stop = 'stop';
  static const String remove = 'rm';
  static const String call = 'call';
  static const String streamCall = 'stream-call';
  static const String legacyStreamCall = 'streamCall';
  static const String inspect = 'inspect';
  static const String legacyLoad = 'load';
  static const String alias = 'alias';
}

String formatToolServerLabel(ToolServerDto? server, String status) {
  if (server != null) {
    return '${server.namespace}/${server.name}:${server.version}';
  }
  return status == 'notRunning'
      ? 'unknown/unknown:unknown'
      : 'unresolved/unresolved:unresolved';
}

class ToolCommand implements Command {
  DaemonClient daemonClient;
  final SudoHelper _sudoHelper;
  final DaemonCompatibility compatibility;
  String? _cachedDaemonApiKey;

  ToolCommand(
    this.daemonClient, {
    SudoHelper? sudoHelper,
    DaemonCompatibility? compatibility,
  }) : _sudoHelper = sudoHelper ?? SudoHelper(),
       compatibility = compatibility ?? DaemonCompatibility(daemonClient);

  @override
  String get name => "${CommandName.tool}";

  @override
  String get description =>
      '${CommandName.opentool} ${CommandName.tool} <command>';

  @override
  void configure(ArgParser parser) {
    parser.addFlag(
      'help',
      abbr: 'h',
      negatable: false,
      help: 'Show help for server commands',
    );

    for (final spec in _toolCommandSpecs) {
      for (final name in [spec.name, ...spec.aliases]) {
        parser.addCommand(name, _buildSubParser(spec));
      }
    }
  }

  ArgParser _buildSubParser(SubCommandSpec spec) {
    final sub = ArgParser();
    sub.addFlag('help', abbr: 'h', negatable: false, help: 'Show help');

    for (final arg in spec.args) {
      if (arg.isPositional) {
        if (arg.fallbackOption != null) {
          sub.addOption(arg.fallbackOption!, hide: true);
        }
        continue;
      }
      if (arg.isFlag) {
        sub.addFlag(
          arg.name,
          abbr: arg.abbreviation,
          aliases: arg.aliases,
          negatable: false,
          help: arg.description,
        );
      } else {
        sub.addOption(
          arg.name,
          abbr: arg.abbreviation,
          aliases: arg.aliases,
          help:
              arg.description +
              (arg.defaultValue != null
                  ? ' (default: ${arg.defaultValue})'
                  : ''),
          defaultsTo: arg.defaultValue,
          valueHelp: arg.name,
        );
      }
    }
    return sub;
  }

  @override
  Future<void> run(ArgResults results) async {
    // Handle main help
    if (results['help'] == true) {
      _printUsage();
      return;
    }
    final sub = results.command;
    if (sub == null) {
      _printUsage();
      if (results.rest.isNotEmpty) exitCode = 2;
      return;
    }
    final spec = _specForCommand(sub.name!)!;
    if (sub['help'] == true) {
      _printSubcommandUsage(spec);
      return;
    }
    if (!_validateInvocation(sub, spec)) {
      return;
    }

    try {
      final requiredCapabilities = <String>[
        'artifactRegistryV2',
        'toolMaterializationV1',
        if (sub.name == ToolCommandName.start) 'startToolTerminalV1',
      ];
      await compatibility.require(capabilities: requiredCapabilities);
    } on DaemonCompatibilityException catch (error) {
      stderr.writeln('Incompatible OpenTool daemon: $error');
      exitCode = 1;
      return;
    } catch (error) {
      stderr.writeln('Failed to verify OpenTool daemon compatibility: $error');
      exitCode = 1;
      return;
    }

    switch (sub.name) {
      case ToolCommandName.list:
        await _handleList(sub);
        break;
      case ToolCommandName.run:
        await _handleRun(sub);
        break;
      case ToolCommandName.start:
        await _handleStart(sub);
        break;
      case ToolCommandName.stop:
        await _handleStop(sub);
        break;
      case ToolCommandName.remove:
        await _handleRemove(sub);
        break;
      case ToolCommandName.call:
        await _handleCall(sub);
        break;
      case ToolCommandName.streamCall:
      case ToolCommandName.legacyStreamCall:
        await _handleStreamCall(sub);
        break;
      case ToolCommandName.inspect:
      case ToolCommandName.legacyLoad:
        await _handleInspect(sub);
        break;
      case ToolCommandName.alias:
        await _handleAlias(sub);
        break;
      default:
        _printUsage();
    }
  }

  void _printUsage() {
    stdout.writeln(
      'Usage: ${CommandName.opentool} ${CommandName.tool} <command>',
    );

    for (final spec in _toolCommandSpecs) {
      _printSpec(spec);
    }

    stdout.writeln(
      '\nRun "${CommandName.opentool} ${CommandName.tool} <command> --help" for command details.',
    );
  }

  void _printSubcommandUsage(SubCommandSpec spec) {
    stdout.writeln(_usageLine(spec));
    stdout.writeln();
    _printSpec(spec, includeName: false);
  }

  void _printSpec(SubCommandSpec spec, {bool includeName = true}) {
    if (includeName) {
      stdout.writeln('  ${spec.name.padRight(12)}${spec.description}');
    } else {
      stdout.writeln(spec.description);
    }
    for (final arg in spec.args) {
      final usage = arg.isPositional
          ? '<${arg.name}>'
          : arg.abbreviation == null
          ? '--${arg.name}'
          : '-${arg.abbreviation}, --${arg.name}';
      final req = ('(${arg.required ? "required" : "optional"})').padRight(12);
      final example = arg.example == null ? '' : 'e.g. ${arg.example}';
      stdout.writeln(
        '    ${usage.padRight(18)} $req ${arg.description.padRight(28)} $example',
      );
    }
    if (spec.args.isNotEmpty) stdout.writeln();
  }

  String _usageLine(SubCommandSpec spec) {
    final parts = <String>[
      'Usage:',
      CommandName.opentool,
      CommandName.tool,
      spec.name,
    ];
    for (final arg in spec.args) {
      if (arg.isPositional) {
        final value = '<${arg.name}>';
        parts.add(arg.required ? value : '[$value]');
      } else if (arg.isFlag) {
        parts.add('[--${arg.name}]');
      } else {
        final value = '--${arg.name} <${arg.name}>';
        parts.add(arg.required ? value : '[$value]');
      }
    }
    return parts.join(' ');
  }

  SubCommandSpec? _specForCommand(String name) {
    for (final spec in _toolCommandSpecs) {
      if (spec.name == name || spec.aliases.contains(name)) return spec;
    }
    return null;
  }

  bool _validateInvocation(ArgResults results, SubCommandSpec spec) {
    final positional = spec.args.where((arg) => arg.isPositional).toList();
    for (var index = 0; index < positional.length; index++) {
      final arg = positional[index];
      final fallback = arg.fallbackOption == null
          ? null
          : results[arg.fallbackOption!] as String?;
      if (arg.required && results.rest.length <= index && fallback == null) {
        return _usageError(spec, 'missing <${arg.name}>');
      }
    }
    if (results.rest.length > positional.length) {
      return _usageError(
        spec,
        'unexpected positional argument "${results.rest[positional.length]}"',
      );
    }
    for (final arg in spec.args.where(
      (arg) => !arg.isPositional && !arg.isFlag && arg.required,
    )) {
      if (results[arg.name] == null) {
        return _usageError(spec, 'missing --${arg.name}');
      }
    }
    return true;
  }

  bool _usageError(SubCommandSpec spec, String message) {
    stderr.writeln('Invalid arguments: $message.');
    stderr.writeln(_usageLine(spec));
    exitCode = 2;
    return false;
  }

  /// opentool tool ls [--all]
  Future<void> _handleList(ArgResults results) async {
    final all = results['all'] == true ? '1' : '0';
    final includeApiKeys = results['with-api-keys'] == true;

    if (includeApiKeys) {
      final hasSudo = await _ensureSudoAccess();
      if (!hasSudo) return;
      final daemonApiKey = await _resolveDaemonApiKey();
      if (daemonApiKey == null) return;
      final tools = await _runDaemonOperation(
        'List Tools',
        () => daemonClient.listToolWithApiKeys(all, daemonApiKey: daemonApiKey),
      );
      if (tools == null) return;
      if (results['json'] == true) {
        stdout.writeln(
          jsonEncode({
            'schemaVersion': 1,
            'tools': tools.map((item) => item.toJson()).toList(),
          }),
        );
        return;
      }
      const title = 'id\talias\tstatus\thost\tport\tapiKey\tserver';
      const separator =
          '================================================================================';
      final lineList = tools
          .map(
            (toolDto) =>
                '${toolDto.id}\t${toolDto.alias}\t${toolDto.status}\t${toolDto.host}\t${toolDto.port}\t${toolDto.apiKey}\t${formatToolServerLabel(toolDto.server, toolDto.status)}',
          )
          .toList();
      final multiline = lineList.join('\n');
      stdout.writeln('$title\n$separator\n$multiline');
      logger.log(
        LogModule.tool,
        'listWithApiKeys.result',
        detail: 'count: ${tools.length}',
      );
      return;
    }

    final toolDtoList = await _runDaemonOperation(
      'List Tools',
      () => daemonClient.listTool(all),
    );
    if (toolDtoList == null) return;

    if (results['json'] == true) {
      stdout.writeln(
        jsonEncode({
          'schemaVersion': 1,
          'tools': toolDtoList.map((item) => item.toJson()).toList(),
        }),
      );
      return;
    }

    const title = 'id\talias\tstatus\thost\tport\tserver';
    const separator =
        '==================================================================';
    final lineList = toolDtoList
        .map(
          (toolDto) =>
              '${toolDto.id}\t${toolDto.alias}\t${toolDto.status}\t${toolDto.host}\t${toolDto.port}\t${formatToolServerLabel(toolDto.server, toolDto.status)}',
        )
        .toList();
    final multiline = lineList.join('\n');

    stdout.writeln('$title\n$separator\n$multiline');
    logger.log(
      LogModule.tool,
      'list.result',
      detail: 'count: ${toolDtoList.length}',
    );
  }

  Future<String?> _resolveDaemonApiKey() async {
    if (_cachedDaemonApiKey != null) return _cachedDaemonApiKey;
    try {
      final listToken = await _issueSudoToken();
      if (listToken == null) return null;
      final existingKeys = await daemonClient.listApiKeys(sudoToken: listToken);
      if (existingKeys.isNotEmpty) {
        _cachedDaemonApiKey = existingKeys.first.apiKey;
        return _cachedDaemonApiKey;
      }
      final createToken = await _issueSudoToken();
      if (createToken == null) return null;
      final created = await daemonClient.createApiKey(
        sudoToken: createToken,
        name: 'opentool-cli',
      );
      _cachedDaemonApiKey = created.apiKey;
      return _cachedDaemonApiKey;
    } catch (error) {
      exitCode = 1;
      stderr.writeln(
        'Failed to resolve daemon API key: ${formatDaemonError(error)}',
      );
      logger.log(
        LogModule.tool,
        'daemonApiKey.resolve.error',
        detail: error.toString(),
        level: Level.SEVERE,
      );
      return null;
    }
  }

  Future<bool> _ensureSudoAccess() async {
    try {
      await _sudoHelper.ensureSudoPrivileges();
      return true;
    } on SudoRequiredException catch (error) {
      exitCode = 1;
      stderr.writeln('❌ ${error.message}');
      stderr.writeln('Please re-run this command with sudo privileges.');
      logger.log(
        LogModule.tool,
        'sudo.missing',
        detail: error.message,
        level: Level.WARNING,
      );
    } catch (error) {
      exitCode = 1;
      stderr.writeln('Failed to verify sudo privileges: $error');
      logger.log(
        LogModule.tool,
        'sudo.verify.error',
        detail: error.toString(),
        level: Level.SEVERE,
      );
    }
    return false;
  }

  Future<String?> _issueSudoToken() async {
    try {
      return await _sudoHelper.issueToken();
    } on SudoRequiredException catch (error) {
      exitCode = 1;
      stderr.writeln('❌ ${error.message}');
      stderr.writeln('Please re-run this command with sudo privileges.');
      logger.log(
        LogModule.tool,
        'sudo.missing',
        detail: error.message,
        level: Level.WARNING,
      );
    } catch (error) {
      exitCode = 1;
      stderr.writeln('Failed to acquire sudo token: $error');
      logger.log(
        LogModule.tool,
        'sudo.token.error',
        detail: error.toString(),
        level: Level.SEVERE,
      );
    }
    return null;
  }

  /// opentool tool run <server-ref> [--host=<host>] [--args <json>]
  Future<void> _handleRun(ArgResults results) async {
    String? serverArg = results.rest.isNotEmpty ? results.rest.first : null;
    if (serverArg == null) {
      stderr.writeln("Missing <server-ref>");
      stderr.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.run} <server-ref> [--host <host>] [--args <json>]",
      );
      exitCode = 2;
      return;
    }
    String? hostType = results['host'] as String?;
    List<String>? extraCmds;
    final rawArgs = results['args'] as String?;
    if (rawArgs != null && rawArgs.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawArgs);
        if (decoded is! List) {
          stderr.writeln('Invalid --args: must be a JSON array of strings.');
          exitCode = 2;
          return;
        }
        final parsed = <String>[];
        for (final entry in decoded) {
          if (entry is! String) {
            stderr.writeln('Invalid --args: must be a JSON array of strings.');
            exitCode = 2;
            return;
          }
          final trimmed = entry.trim();
          if (trimmed.isEmpty) {
            stderr.writeln('Invalid --args: empty values are not allowed.');
            exitCode = 2;
            return;
          }
          parsed.add(entry);
        }
        if (parsed.isNotEmpty) {
          extraCmds = parsed;
        }
      } on FormatException {
        stderr.writeln('Invalid --args: must be valid JSON.');
        exitCode = 2;
        return;
      }
    }
    if (extraCmds != null && extraCmds.any(_containsReservedCliArgument)) {
      stderr.writeln(
        'Invalid --args: cannot include reserved runtime arguments: '
        '--$CLI_ARGUMENT_TAG, --$CLI_ARGUMENT_HOST, '
        '--$CLI_ARGUMENT_PORT, --$CLI_ARGUMENT_APIKEYS.',
      );
      exitCode = 2;
      return;
    }
    void reportError(
      Object error,
      StackTrace stackTrace, {
      String? resolvedId,
    }) {
      exitCode = 1;
      final message = _formatSseError(error);
      stderr.writeln('Run failed: $message');
      logger.log(
        LogModule.tool,
        'run.error',
        detail:
            'serverArg: $serverArg serverId: ${resolvedId ?? ''} error: $message',
        level: Level.SEVERE,
      );
    }

    try {
      final resolvedServerId = await _resolveServerId(serverArg);
      if (resolvedServerId == null) return;

      final CommandResultDto result = await daemonClient.runServer(
        resolvedServerId,
        hostType ?? HostType.ANY,
        timeoutSeconds: 5,
        extraCmds: extraCmds,
      );
      final output = result.output?.trim();
      if (output != null && output.isNotEmpty) {
        stdout.writeln(output);
      }
      final error = result.error?.trim();
      if (error != null && error.isNotEmpty) {
        exitCode = 1;
        stderr.writeln(error);
      } else {
        stdout.writeln(
          'Tool is now starting in the daemon; use "${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.list}" to check its status.',
        );
      }
    } on SseRequestException catch (error, stackTrace) {
      reportError(error, stackTrace);
    } catch (error, stackTrace) {
      reportError(error, stackTrace);
    }
    logger.log(
      LogModule.tool,
      'run.request',
      detail: 'serverArg: $serverArg hostType: ${hostType ?? HostType.ANY}',
    );
  }

  Future<String?> _resolveServerId(String arg) async {
    final servers = await daemonClient.listServer();
    final resolution = ServerReferenceResolver.resolve(servers, arg);
    if (resolution.serverId != null) return resolution.serverId;

    exitCode = 1;
    stderr.writeln('❌ ${resolution.error}');
    logger.log(
      LogModule.tool,
      'run.resolve.miss',
      detail: 'arg: $arg',
      level: Level.WARNING,
    );
    return null;
  }

  /// opentool tool start <tool_id>
  Future<void> _handleStart(ArgResults results) async {
    String? tool_id = results.rest.isNotEmpty ? results.rest.first : null;
    if (tool_id == null) {
      stderr.writeln("Missing <tool-id>");
      stderr.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.start} <toolId>",
      );
      exitCode = 2;
      return;
    }
    void reportError(Object error, StackTrace stackTrace) {
      exitCode = 1;
      final message = _formatSseError(error);
      stderr.writeln('Start failed: $message');
      logger.log(
        LogModule.tool,
        'start.error',
        detail: 'toolId: $tool_id error: $message',
        level: Level.SEVERE,
      );
    }

    try {
      await daemonClient.startTool(
        tool_id,
        onData: (CommandResultDto result) {
          final output = result.output;
          if (output != null && output.trim().isNotEmpty) {
            stdout.writeln(output);
          }
          final error = result.error;
          if (error != null && error.trim().isNotEmpty) {
            stderr.writeln(error);
          }
        },
        onError: (_) {},
      );
    } on SseRequestException catch (error, stackTrace) {
      reportError(error, stackTrace);
    } catch (error, stackTrace) {
      reportError(error, stackTrace);
    }
    logger.log(LogModule.tool, 'start.request', detail: 'toolId: $tool_id');
  }

  /// opentool tool stop <tool_id>
  Future<void> _handleStop(ArgResults results) async {
    String? toolId = results.rest.isNotEmpty ? results.rest.first : null;
    if (toolId == null) {
      stderr.writeln("Missing <tool-id>");
      stderr.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.stop} <tool_id>",
      );
      exitCode = 2;
      return;
    }
    final toolIdDto = await _runDaemonOperation(
      'Stop Tool',
      () => daemonClient.stopTool(toolId),
    );
    if (toolIdDto == null) return;
    stdout.writeln("Stop successfully: ${toolIdDto.id}");
    logger.log(
      LogModule.tool,
      'stop.success',
      detail: 'toolId: ${toolIdDto.id}',
    );
  }

  /// opentool tool rm <tool_id>
  Future<void> _handleRemove(ArgResults results) async {
    final String? toolId = results.rest.isNotEmpty ? results.rest.first : null;
    if (toolId == null) {
      stderr.writeln("Missing <tool-id>");
      stderr.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.remove} <tool_id>",
      );
      exitCode = 2;
      return;
    }
    final toolIdDto = await _runDaemonOperation(
      'Remove Tool',
      () => daemonClient.deleteTool(toolId),
    );
    if (toolIdDto == null) return;
    stdout.writeln("Removed successfully: ${toolIdDto.id}");
    logger.log(
      LogModule.tool,
      'remove.success',
      detail: 'toolId: ${toolIdDto.id}',
    );
  }

  /// opentool tool call <tool-id> <function> [--call-id <id>] [--arguments <json>]
  Future<void> _handleCall(ArgResults results) async {
    String? toolId = results.rest.isNotEmpty ? results.rest.first : null;
    if (toolId == null) {
      stderr.writeln("Missing <tool-id>");
      stderr.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.call} <tool-id> <function> [--call-id <id>] [--arguments <json>]",
      );
      exitCode = 2;
      return;
    }
    String? id = results['call-id'] as String?;
    id ??= uniqueId();
    final name = results.rest.length > 1
        ? results.rest[1]
        : results['function'] as String;
    String? argumentsString = results['arguments'] as String?;
    argumentsString ??= "{}";
    final arguments = _parseArguments(argumentsString);
    if (arguments == null) return;
    FunctionCall functionCall = FunctionCall(
      id: id,
      name: name,
      arguments: arguments,
    );
    final toolReturn = await _runDaemonOperation(
      'Call Tool',
      () => daemonClient.callTool(toolId, functionCall),
    );
    if (toolReturn == null) return;

    stdout.writeln(
      results['json'] == true
          ? jsonEncode(toolReturn.toJson())
          : toolReturn.toJson(),
    );
    logger.log(
      LogModule.tool,
      'call.result',
      detail: toolReturn.toJson().toString(),
    );
  }

  /// opentool tool stream-call <tool-id> <function> [--call-id <id>] [--arguments <json>]
  Future<void> _handleStreamCall(ArgResults results) async {
    String? toolId = results.rest.isNotEmpty ? results.rest.first : null;
    if (toolId == null) {
      stderr.writeln("Missing <tool-id>");
      stderr.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.streamCall} <tool-id> <function> [--call-id <id>] [--arguments <json>]",
      );
      exitCode = 2;
      return;
    }
    String? id = results['call-id'] as String?;
    id ??= uniqueId();
    final name = results.rest.length > 1
        ? results.rest[1]
        : results['function'] as String;
    String? argumentsString = results['arguments'] as String?;
    argumentsString ??= "{}";
    final arguments = _parseArguments(argumentsString);
    if (arguments == null) return;
    FunctionCall functionCall = FunctionCall(
      id: id,
      name: name,
      arguments: arguments,
    );
    void reportError(Object error, StackTrace stackTrace) {
      exitCode = 1;
      final message = _formatSseError(error);
      stderr.writeln('Stream call failed: $message');
      logger.log(
        LogModule.tool,
        'streamCall.error',
        detail: 'toolId: $toolId error: $message',
        level: Level.SEVERE,
      );
    }

    try {
      await daemonClient.streamCallTool(
        toolId,
        functionCall,
        onEvent: (String event, Map<String, dynamic> data) {
          stdout.writeln(
            results['json'] == true
                ? jsonEncode({'event': event, 'data': data})
                : "$event: ${jsonEncode(data)}",
          );
          if (event == 'done') return;
        },
        onError: reportError,
      );
    } on SseRequestException catch (error, stackTrace) {
      reportError(error, stackTrace);
      exitCode = 1;
    } catch (error, stackTrace) {
      if (error is DioException) {
        _printDioError('Stream call failed', error);
      } else {
        reportError(error, stackTrace);
      }
      exitCode = 1;
    }
    logger.log(
      LogModule.tool,
      'streamCall.request',
      detail: 'toolId: $toolId callId: $id',
    );
  }

  /// opentool tool inspect <tool-id> [--json]
  Future<void> _handleInspect(ArgResults results) async {
    String? toolId = results.rest.isNotEmpty ? results.rest.first : null;
    if (toolId == null) {
      stderr.writeln("Missing <tool-id>");
      stderr.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.inspect} <tool-id> [--json]",
      );
      exitCode = 2;
      return;
    }
    final opentool = await _runDaemonOperation(
      'Inspect Tool',
      () => daemonClient.loadTool(toolId),
    );
    if (opentool == null) return;
    final value = opentool.toJson();
    stdout.writeln(results['json'] == true ? jsonEncode(value) : value);
    logger.log(
      LogModule.tool,
      'load.result',
      detail: opentool.toJson().toString(),
    );
  }

  /// opentool tool alias <tool-id> <alias>
  Future<void> _handleAlias(ArgResults results) async {
    String? toolId = results.rest.isNotEmpty ? results.rest.first : null;
    if (toolId == null) {
      stderr.writeln("Missing <tool-id>");
      stderr.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.alias} <tool-id> <alias>",
      );
      exitCode = 2;
      return;
    }
    final newAlias = results.rest.length > 1
        ? results.rest[1]
        : results['alias'] as String;
    final toolDto = await _runDaemonOperation(
      'Update Tool alias',
      () => daemonClient.setAliasTool(toolId, newAlias),
    );
    if (toolDto == null) return;
    String title = "id\talias\tstatus\thost\tport";
    String separator = "===================================";
    String line =
        "${toolDto.id}\t${toolDto.alias}\t${toolDto.status}\t${toolDto.host}\t${toolDto.port}";
    stdout.writeln("$title\n$separator\n$line");
    logger.log(
      LogModule.tool,
      'alias.success',
      detail: 'toolId: ${toolDto.id} alias: ${toolDto.alias}',
    );
  }

  String _formatSseError(Object error) {
    if (error is DaemonApiException) return formatDaemonError(error);
    if (error is SocketException) {
      return 'OpenTool daemon is not reachable at '
          '${daemonClient.host}:${daemonClient.port}. Start AgentOS or opentoold, then retry.';
    }
    if (error is SseRequestException) {
      return formatDaemonError(DaemonApiException.fromSseRequest(error));
    }
    return error.toString();
  }

  Future<T?> _runDaemonOperation<T>(
    String label,
    Future<T> Function() operation,
  ) async {
    try {
      return await operation();
    } catch (error) {
      exitCode = 1;
      final message = formatDaemonError(error);
      stderr.writeln('$label failed: $message');
      logger.log(
        LogModule.tool,
        'operation.error',
        detail: '$label: $message',
        level: Level.SEVERE,
      );
      return null;
    }
  }

  Map<String, dynamic>? _parseArguments(String value) {
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException {
      // Report the stable validation error below.
    }
    stderr.writeln('Invalid --arguments: must be a JSON object.');
    exitCode = 2;
    return null;
  }

  bool _containsReservedCliArgument(String arg) {
    const reserved = [
      CLI_ARGUMENT_TAG,
      CLI_ARGUMENT_HOST,
      CLI_ARGUMENT_PORT,
      CLI_ARGUMENT_APIKEYS,
    ];
    for (final name in reserved) {
      if (arg.contains('--$name')) return true;
    }
    return false;
  }

  void _printDioError(String label, DioException error) {
    final message = formatDaemonError(error);
    stderr.writeln('$label: $message');
    logger.log(
      LogModule.tool,
      'dio.error',
      detail: '$label: $message',
      level: Level.SEVERE,
    );
  }
}

const _toolCommandSpecs = [
  SubCommandSpec(ToolCommandName.list, 'List running OpenTool Instances', [
    CommandArgumentSpec(
      name: 'all',
      abbreviation: 'a',
      isFlag: true,
      description: 'Show all tools including stopped ones.',
      example: '--all',
    ),
    CommandArgumentSpec(
      name: 'with-api-keys',
      isFlag: true,
      description: 'Include daemon-issued API keys in the output.',
      example: '--with-api-keys',
    ),
    CommandArgumentSpec(
      name: 'json',
      isFlag: true,
      description: 'Output stable JSON.',
    ),
  ]),
  SubCommandSpec(ToolCommandName.run, 'Start a tool instance from a server', [
    CommandArgumentSpec(
      name: 'server-ref',
      required: true,
      isPositional: true,
      description:
          'Server ID, namespace/name:version, or unique name[:version].',
    ),
    CommandArgumentSpec(
      name: 'host',
      abbreviation: 'H',
      aliases: ['hostType'],
      required: false,
      defaultValue: '0.0.0.0',
      description: 'Bind host, 0.0.0.0 for any, 127.0.0.1 for localhost.',
      example: '--host 127.0.0.1',
    ),
    CommandArgumentSpec(
      name: 'args',
      required: false,
      description:
          'JSON array appended after the Opentoolfile CMD (no reserved runtime args).',
      example: '--args \'["--foo bar", "--baz qux"]\'',
    ),
  ]),
  SubCommandSpec(ToolCommandName.start, 'Start a tool instance', [
    CommandArgumentSpec(
      name: 'tool-id',
      required: true,
      isPositional: true,
      description: 'Tool ID to start a tool.',
    ),
  ]),
  SubCommandSpec('stop', 'Stop a running tool instance', [
    CommandArgumentSpec(
      name: 'tool-id',
      required: true,
      isPositional: true,
      description: 'Tool instance ID.',
    ),
  ]),
  SubCommandSpec(ToolCommandName.remove, 'Remove a tool instance', [
    CommandArgumentSpec(
      name: 'tool-id',
      required: true,
      isPositional: true,
      description: 'Tool instance ID.',
    ),
  ]),
  SubCommandSpec(
    'call',
    'Call a tool and wait for result',

    /// opentool tool call <tool-id> <function> [--call-id <id>] [--arguments <json>]
    [
      CommandArgumentSpec(
        name: 'tool-id',
        required: true,
        isPositional: true,
        description: 'Tool instance ID.',
      ),
      CommandArgumentSpec(
        name: 'function',
        required: true,
        isPositional: true,
        fallbackOption: 'function',
        description: 'Function to call.',
      ),
      CommandArgumentSpec(
        name: 'call-id',
        aliases: ['callId'],
        required: false,
        description: 'Identify the call.',
        example: '--call-id <id>',
      ),
      CommandArgumentSpec(
        name: 'arguments',
        required: false,
        defaultValue: '{}',
        description: 'Identify the call.',
        example: '--arguments \'{"arg1": "value1", "arg2": "value2"}\'',
      ),
      CommandArgumentSpec(
        name: 'json',
        isFlag: true,
        description: 'Output stable JSON.',
      ),
    ],
  ),
  SubCommandSpec(
    ToolCommandName.streamCall,
    'Call a tool and stream result',
    [
      CommandArgumentSpec(
        name: 'tool-id',
        required: true,
        isPositional: true,
        description: 'Tool instance ID',
      ),
      CommandArgumentSpec(
        name: 'function',
        required: true,
        isPositional: true,
        fallbackOption: 'function',
        description: 'Function to call.',
      ),
      CommandArgumentSpec(
        name: 'call-id',
        aliases: ['callId'],
        required: false,
        description: 'Identify the call.',
        example: '--call-id <id>',
      ),
      CommandArgumentSpec(
        name: 'arguments',
        required: false,
        defaultValue: '{}',
        description: 'Identify the call.',
        example: '--arguments \'{"arg1": "value1", "arg2": "value2"}\'',
      ),
      CommandArgumentSpec(
        name: 'json',
        isFlag: true,
        description: 'Output JSON Lines events.',
      ),
    ],
    aliases: [ToolCommandName.legacyStreamCall],
  ),
  SubCommandSpec(
    ToolCommandName.inspect,
    'Inspect a tool definition',
    [
      CommandArgumentSpec(
        name: 'tool-id',
        required: true,
        isPositional: true,
        description: 'Tool instance ID.',
      ),
      CommandArgumentSpec(
        name: 'json',
        isFlag: true,
        description: 'Output stable JSON.',
      ),
    ],
    aliases: [ToolCommandName.legacyLoad],
  ),
  SubCommandSpec('alias', 'Modify alias of a tool', [
    CommandArgumentSpec(
      name: 'tool-id',
      required: true,
      isPositional: true,
      description: 'Tool instance ID.',
    ),
    CommandArgumentSpec(
      name: 'alias',
      required: true,
      isPositional: true,
      fallbackOption: 'alias',
      description: 'New alias for tool.',
    ),
  ]),
];
