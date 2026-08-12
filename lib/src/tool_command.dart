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
  static const String streamCall = 'streamCall';
  static const String load = 'load';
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
      final sub = ArgParser();
      sub.addFlag('help', abbr: 'h', negatable: false, help: 'Show help');

      for (final arg in spec.args) {
        if (arg.isPositional) continue;

        sub.addOption(
          arg.name,
          help:
              arg.description +
              (arg.defaultValue != null
                  ? ' (default: ${arg.defaultValue})'
                  : ''),
          defaultsTo: arg.defaultValue,
          valueHelp: arg.name,
        );
      }

      parser.addCommand(spec.name, sub);
    }
  }

  @override
  Future<void> run(ArgResults results) async {
    // Handle main help
    if (results['help'] == true) {
      _printUsage();
      return;
    }
    final sub = results.command;
    if (sub == null || sub['help'] == true) {
      _printUsage();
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
        await _handleStreamCall(sub);
        break;
      case ToolCommandName.load:
        await _handleLoad(sub);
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
      stdout.writeln('  ${spec.name.padRight(12)}${spec.description}');
      if (spec.args.isNotEmpty) {
        for (final arg in spec.args) {
          final flag = arg.isPositional
              ? '<${arg.name}>'.padRight(18)
              : ('--${arg.name}').padRight(18);
          final req = ('(${arg.required ? "required" : "optional"})').padRight(
            12,
          );
          final desc = arg.description.padRight(28);
          final example = arg.example != null ? 'e.g. ${arg.example}' : '';

          stdout.writeln('    $flag $req $desc $example');
        }
        stdout.writeln('');
      }
    }

    stdout.writeln(
      '\nRun "${CommandName.opentool} ${CommandName.tool} <command> --help" for command details.',
    );
  }

  /// opentool tool ls [--all]
  Future<void> _handleList(ArgResults results) async {
    final String? all = results['all'] as String?;
    final includeApiKeys = _isTruthy(results['withApiKeys'] as String?);

    if (includeApiKeys) {
      final hasSudo = await _ensureSudoAccess();
      if (!hasSudo) return;
      final daemonApiKey = await _resolveDaemonApiKey();
      if (daemonApiKey == null) return;
      final tools = await daemonClient.listToolWithApiKeys(
        all,
        daemonApiKey: daemonApiKey,
      );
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

    final toolDtoList = await daemonClient.listTool(all);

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

  bool _isTruthy(String? value) {
    if (value == null) return false;
    final normalized = value.trim().toLowerCase();
    return normalized == '1' ||
        normalized == 'true' ||
        normalized == 'yes' ||
        normalized == 'y';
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
      stderr.writeln('Failed to resolve daemon API key: $error');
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
      stderr.writeln('❌ ${error.message}');
      stderr.writeln('Please re-run this command with sudo privileges.');
      logger.log(
        LogModule.tool,
        'sudo.missing',
        detail: error.message,
        level: Level.WARNING,
      );
    } catch (error) {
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
      stderr.writeln('❌ ${error.message}');
      stderr.writeln('Please re-run this command with sudo privileges.');
      logger.log(
        LogModule.tool,
        'sudo.missing',
        detail: error.message,
        level: Level.WARNING,
      );
    } catch (error) {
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

  /// opentool tool run <serverId|namespace/name:version|name[:version]> [--hostType=<hostType>] [--args <json>]
  Future<void> _handleRun(ArgResults results) async {
    String? serverArg = results.rest.isNotEmpty ? results.rest.first : null;
    if (serverArg == null) {
      stdout.writeln("❌ Missing <serverId>");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.run} <serverId|namespace/name:version|name[:version]> [--hostType=<hostType>] [--args <json>]",
      );
      return;
    }
    String? hostType = results['hostType'] as String?;
    List<String>? extraCmds;
    final rawArgs = results['args'] as String?;
    if (rawArgs != null && rawArgs.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawArgs);
        if (decoded is! List) {
          stdout.writeln('❌ Invalid --args: must be a JSON array of strings.');
          return;
        }
        final parsed = <String>[];
        for (final entry in decoded) {
          if (entry is! String) {
            stdout.writeln(
              '❌ Invalid --args: must be a JSON array of strings.',
            );
            return;
          }
          final trimmed = entry.trim();
          if (trimmed.isEmpty) {
            stdout.writeln('❌ Invalid --args: empty values are not allowed.');
            return;
          }
          parsed.add(entry);
        }
        if (parsed.isNotEmpty) {
          extraCmds = parsed;
        }
      } on FormatException {
        stdout.writeln('❌ Invalid --args: must be valid JSON.');
        return;
      }
    }
    if (extraCmds != null && extraCmds.any(_containsReservedCliArgument)) {
      stdout.writeln(
        '❌ Invalid --args: cannot include reserved runtime arguments: '
        '--$CLI_ARGUMENT_TAG, --$CLI_ARGUMENT_HOST, '
        '--$CLI_ARGUMENT_PORT, --$CLI_ARGUMENT_APIKEYS.',
      );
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
      stdout.writeln("❌ Missing <tool_id>");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.start} <toolId>",
      );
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
      stdout.writeln("❌ Missing <tool_id>");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.stop} <tool_id>",
      );
      return;
    }
    ToolIdDto toolIdDto = await daemonClient.stopTool(toolId);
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
      stdout.writeln("❌ Missing <tool_id>");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.remove} <tool_id>",
      );
      return;
    }
    final ToolIdDto toolIdDto = await daemonClient.deleteTool(toolId);
    stdout.writeln("Removed successfully: ${toolIdDto.id}");
    logger.log(
      LogModule.tool,
      'remove.success',
      detail: 'toolId: ${toolIdDto.id}',
    );
  }

  /// opentool tool call <tool_id> --callId <callId> --function <functionName> --arguments <json>
  Future<void> _handleCall(ArgResults results) async {
    String? toolId = results.rest.isNotEmpty ? results.rest.first : null;
    if (toolId == null) {
      stdout.writeln("❌ Missing <tool_id>");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.call} <tool_id> --callId <callId> --function <name> --arguments <json>",
      );
      return;
    }
    String? id = results['callId'] as String?;
    id ??= uniqueId();
    String name = results['function'] as String;
    String? argumentsString = results['arguments'] as String?;
    argumentsString ??= "{}";
    Map<String, dynamic> arguments = jsonDecode(argumentsString);
    FunctionCall functionCall = FunctionCall(
      id: id,
      name: name,
      arguments: arguments,
    );
    ToolReturn toolReturn;
    try {
      toolReturn = await daemonClient.callTool(toolId, functionCall);
    } on DioException catch (error) {
      _printDioError('Call failed', error);
      exitCode = 1;
      return;
    } catch (error) {
      stderr.writeln('Call failed: $error');
      exitCode = 1;
      return;
    }

    stdout.writeln("${toolReturn.toJson()}");
    logger.log(
      LogModule.tool,
      'call.result',
      detail: toolReturn.toJson().toString(),
    );
  }

  /// opentool tool stream-call <tool_id> --callId <callId> --function <functionName> --arguments <json>
  Future<void> _handleStreamCall(ArgResults results) async {
    String? toolId = results.rest.isNotEmpty ? results.rest.first : null;
    if (toolId == null) {
      stdout.writeln("❌ Missing <tool_id>");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.streamCall} <tool_id> --callId <callId> --function <name> --arguments <json>",
      );
      return;
    }
    String? id = results['callId'] as String?;
    id ??= uniqueId();
    String name = results['function'] as String;
    String? argumentsString = results['arguments'] as String?;
    argumentsString ??= "{}";
    Map<String, dynamic> arguments = jsonDecode(argumentsString);
    FunctionCall functionCall = FunctionCall(
      id: id,
      name: name,
      arguments: arguments,
    );
    void reportError(Object error, StackTrace stackTrace) {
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
          stdout.writeln("$event: ${jsonEncode(data)}");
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

  /// opentool tool load <tool_id>
  Future<void> _handleLoad(ArgResults results) async {
    String? toolId = results.rest.isNotEmpty ? results.rest.first : null;
    if (toolId == null) {
      stdout.writeln("❌ Missing <tool_id>");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.load} <tool_id>",
      );
      return;
    }
    OpenTool? opentool = await daemonClient.loadTool(toolId);
    stdout.writeln("${opentool?.toJson()}");
    logger.log(
      LogModule.tool,
      'load.result',
      detail: opentool?.toJson().toString() ?? '{}',
    );
  }

  /// opentool tool alias <tool_id> --alias <newAlias>
  Future<void> _handleAlias(ArgResults results) async {
    String? toolId = results.rest.isNotEmpty ? results.rest.first : null;
    if (toolId == null) {
      stdout.writeln("❌ Missing <tool_id>");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.tool} ${ToolCommandName.alias} <tool_id> --alias <newAlias>",
      );
      return;
    }
    String newAlias = results['alias'] as String;
    ToolDto toolDto = await daemonClient.setAliasTool(toolId, newAlias);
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
      final body = error.body.trim().isEmpty ? '<no body>' : error.body.trim();
      return 'HTTP ${error.statusCode} $body';
    }
    return error.toString();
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
    final status = error.response?.statusCode;
    final body = error.response?.data;
    final bodyText = body == null ? '<no body>' : body.toString();
    stderr.writeln('$label: HTTP ${status ?? "?"} $bodyText');
    logger.log(
      LogModule.tool,
      'dio.error',
      detail: '$label status: $status body: $bodyText',
      level: Level.SEVERE,
    );
  }
}

const _toolCommandSpecs = [
  SubCommandSpec(ToolCommandName.list, 'List running OpenTool Instances', [
    CommandArgumentSpec(
      name: 'all',
      required: false,
      defaultValue: '0',
      description: 'Show all tools including stopped ones.',
      example: '--all 1',
    ),
    CommandArgumentSpec(
      name: 'withApiKeys',
      required: false,
      defaultValue: '0',
      description: 'Include daemon-issued API keys in the output.',
      example: '--withApiKeys 1',
    ),
  ]),
  SubCommandSpec(ToolCommandName.run, 'Start a tool instance from a server', [
    CommandArgumentSpec(
      name: 'server_id',
      required: true,
      isPositional: true,
      description:
          'Server ID, namespace/name:version, or unique name[:version].',
    ),
    CommandArgumentSpec(
      name: 'hostType',
      required: false,
      defaultValue: '0.0.0.0',
      description:
          'Server Host Type, 0.0.0.0 for any, 127.0.0.1 for localhost.',
      example: '--hostType 127.0.0.1',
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
      name: 'tool_id',
      required: true,
      isPositional: true,
      description: 'Tool ID to start a tool.',
    ),
  ]),
  SubCommandSpec('stop', 'Stop a running tool instance', [
    CommandArgumentSpec(
      name: 'id',
      required: true,
      isPositional: true,
      description: 'Tool instance ID.',
    ),
  ]),
  SubCommandSpec(ToolCommandName.remove, 'Remove a tool instance', [
    CommandArgumentSpec(
      name: 'id',
      required: true,
      isPositional: true,
      description: 'Tool instance ID.',
    ),
  ]),
  SubCommandSpec(
    'call',
    'Call a tool and wait for result',

    /// opentool tool stream-call --id <tool_id> --callId <callId> --function <functionName> --arguments <json>
    [
      CommandArgumentSpec(
        name: 'id',
        required: true,
        isPositional: true,
        description: 'Tool instance ID.',
      ),
      CommandArgumentSpec(
        name: 'callId',
        required: false,
        description: 'Identify the call.',
        example: '--callId <callId>',
      ),
      CommandArgumentSpec(
        name: 'function',
        required: true,
        description: 'Function be called.',
        example: '--function <functionName>',
      ),
      CommandArgumentSpec(
        name: 'arguments',
        required: false,
        defaultValue: '{}',
        description: 'Identify the call.',
        example: '--arguments \'{"arg1": "value1", "arg2": "value2"}\'',
      ),
    ],
  ),
  SubCommandSpec(ToolCommandName.streamCall, 'Call a tool and stream result', [
    CommandArgumentSpec(
      name: 'id',
      required: true,
      isPositional: true,
      description: 'Tool instance ID',
    ),
    CommandArgumentSpec(
      name: 'callId',
      required: false,
      description: 'Identify the call.',
      example: '--callId <callId>',
    ),
    CommandArgumentSpec(
      name: 'function',
      required: true,
      description: 'Function be called.',
      example: '--function <functionName>',
    ),
    CommandArgumentSpec(
      name: 'arguments',
      required: false,
      defaultValue: '{}',
      description: 'Identify the call.',
      example: '--arguments \'{"arg1": "value1", "arg2": "value2"}\'',
    ),
  ]),
  SubCommandSpec('load', 'Load a tool into memory', [
    CommandArgumentSpec(
      name: 'id',
      required: true,
      isPositional: true,
      description: 'Tool instance ID.',
    ),
  ]),
  SubCommandSpec('alias', 'Modify alias of a tool', [
    CommandArgumentSpec(
      name: 'id',
      required: true,
      isPositional: true,
      description: 'Tool instance ID.',
    ),
    CommandArgumentSpec(
      name: 'alias',
      required: true,
      isPositional: true,
      description: 'New alias for tool.',
    ),
  ]),
];
