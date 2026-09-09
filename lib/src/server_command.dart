import 'dart:convert';
import 'dart:io';
import 'package:args/args.dart';
import 'package:logging/logging.dart';
import 'package:opentool_cli/src/util/shell_prompt.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:opentool_dart/opentool_client.dart';
import 'command.dart';
import 'daemon_compatibility.dart';
import 'daemon_error.dart';
import 'hub/hub_error.dart';
import 'hub/registry.dart';
import 'hub/tool_ref.dart';
import 'server_reference_resolver.dart';
import 'util/path_util.dart';
import 'util/logger.dart';

class ServerCommandName {
  static const String list = 'ls';
  static const String build = 'build';
  static const String remove = 'rm';
  static const String pull = 'pull';
  static const String export = 'export';
  static const String import = 'import';
  static const String alias = 'alias';
}

typedef BuildServerOperation =
    Future<void> Function(
      BuildInfoDto buildInfoDto, {
      required void Function(EventMessageDto startMessage) onStart,
      required void Function(CommandOutputDto commandOutput) onData,
      required void Function(EventMessageDto doneMessage) onDone,
      void Function(Object error, StackTrace stackTrace)? onError,
    });

class ServerCommand implements Command {
  DaemonClient daemonClient;
  final RegistryResolver? registries;
  final DaemonCompatibility compatibility;
  final BuildServerOperation? _buildServerOperation;

  ServerCommand(
    this.daemonClient, {
    this.registries,
    DaemonCompatibility? compatibility,
    BuildServerOperation? buildServerOperation,
  }) : compatibility = compatibility ?? DaemonCompatibility(daemonClient),
       _buildServerOperation = buildServerOperation;

  @override
  String get name => "${CommandName.server}";

  @override
  String get description =>
      '${CommandName.opentool} ${CommandName.server} <command>';

  @override
  void configure(ArgParser parser) {
    parser.addFlag(
      'help',
      abbr: 'h',
      negatable: false,
      help: 'Show help for server commands',
    );

    for (final spec in _serverCommandSpecs) {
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
      if (results.rest.isNotEmpty) {
        exitCode = 2;
      }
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

    final requiredCapabilities = <String>['artifactRegistryV2'];
    if (sub.name == ServerCommandName.build) {
      requiredCapabilities.add('buildSseTerminalV1');
    }
    if (sub.name == ServerCommandName.pull) {
      requiredCapabilities.add('pullSseV1');
    }
    try {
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
      case ServerCommandName.list:
        await _handleList(sub);
        break;
      case ServerCommandName.build:
        await _handleBuild(sub);
        break;
      case ServerCommandName.remove:
        await _handleRemove(sub);
        break;
      case ServerCommandName.pull:
        await _handlePull(sub);
        break;
      case ServerCommandName.export:
        await _handleExport(sub);
        break;
      case ServerCommandName.import:
        await _handleImport(sub);
        break;
      case ServerCommandName.alias:
        await _handleAlias(sub);
        break;
      default:
        _printUsage();
    }
  }

  void _printUsage() {
    print('Usage: ${CommandName.opentool} ${CommandName.server} <command>');
    for (final spec in _serverCommandSpecs) {
      _printSpec(spec);
    }

    stdout.writeln(
      '\nRun "${CommandName.opentool} ${CommandName.server} <command> --help" for command details.',
    );
  }

  void _printSubcommandUsage(SubCommandSpec spec) {
    stdout.writeln(_usageLine(spec));
    stdout.writeln();
    _printSpec(spec, includeName: false);
  }

  void _printSpec(SubCommandSpec spec, {bool includeName = true}) {
    if (includeName) {
      stdout.writeln('  ${spec.name.padRight(10)}${spec.description}');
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
      CommandName.server,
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
    for (final spec in _serverCommandSpecs) {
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

  /// opentool server ls
  Future<void> _handleList(ArgResults results) async {
    final serverDtoList = await _runDaemonOperation(
      'List Servers',
      daemonClient.listServer,
    );
    if (serverDtoList == null) return;

    if (results['json'] == true) {
      stdout.writeln(
        jsonEncode({
          'schemaVersion': 1,
          'servers': serverDtoList.map((item) => item.toJson()).toList(),
        }),
      );
      return;
    }

    String title = "id\talias\tregistry\tnamespace\tname\tversion";
    String separator = "===================================";
    List<String> lineList = [];

    serverDtoList.forEach((serverDto) {
      String id = serverDto.id;
      String alias = serverDto.alias;
      String registry = serverDto.registry;
      String namespace = serverDto.namespace;
      String name = serverDto.name;
      String version = serverDto.version;
      String line =
          "${id}\t${alias}\t${registry}\t${namespace}\t${name}\t${version}";
      lineList.add(line);
    });

    String multiline = lineList.join('\n');

    stdout.writeln("$title\n$separator\n$multiline");
    logger.log(
      LogModule.server,
      'list.result',
      detail: 'count: ${serverDtoList.length}',
    );
  }

  /// opentool server build --file <opentoolfile> --name <name> [--tag <tag>]
  Future<void> _handleBuild(ArgResults results) async {
    String opentoolfile = results['file'] as String;
    String name = results['name'] as String;
    String? tag = results['tag'] as String?;

    String opentoolfilePath = PathUtil.absolute(opentoolfile);

    BuildInfoDto buildInfoDto = BuildInfoDto(
      opentoolfile: opentoolfilePath,
      name: name,
      tag: tag ?? NULL_TAG,
    );
    logger.log(
      LogModule.server,
      'build.request',
      detail: 'name: $name tag: ${tag ?? NULL_TAG} file: $opentoolfilePath',
    );
    bool hasErrored = false;
    void reportError(Object error, StackTrace stackTrace) {
      if (hasErrored) return;
      hasErrored = true;
      exitCode = 1;
      final message = _formatSseError(error);
      stderr.writeln('Build failed: $message');
      logger.log(
        LogModule.server,
        'build.error',
        detail:
            'name: $name tag: ${tag ?? NULL_TAG} file: $opentoolfilePath, error: $message',
        level: Level.SEVERE,
      );
    }

    bool scriptBannerShown = false;
    void printBanner(String label) {
      if (!scriptBannerShown && label == 'start') {
        scriptBannerShown = true;
        stdout.writeln('\n========== Build Script Output ==========');
      } else if (scriptBannerShown && label == 'end') {
        stdout.writeln('========== End Build Script ==========');
        scriptBannerShown = false;
      }
    }

    try {
      final buildServer = _buildServerOperation ?? _runTerminalBuild;
      await buildServer(
        buildInfoDto,
        onStart: (EventMessageDto startMessage) {
          logger.log(
            LogModule.server,
            'build.start',
            detail:
                'name: $name tag: ${tag ?? NULL_TAG} file: $opentoolfilePath',
          );
          printBanner('start');
        },
        onData: (CommandOutputDto dataMessage) {
          final prompt = ShellPrompt(colored: true);
          final script = dataMessage.script;
          final output = dataMessage.output;
          if (script.isNotEmpty) {
            stdout.writeln("${prompt.build()}$script");
          }
          if (output.isNotEmpty) {
            stdout.writeln("$output");
          }
        },
        onDone: (EventMessageDto doneMessage) {
          printBanner('end');
          logger.log(
            LogModule.server,
            'build.done',
            detail: doneMessage.message,
          );
        },
        onError: reportError,
      );
    } on SseRequestException catch (error, stackTrace) {
      reportError(error, stackTrace);
    } catch (error, stackTrace) {
      reportError(error, stackTrace);
    }

    if (hasErrored) {
      if (scriptBannerShown) {
        stdout.writeln('========== End Build Script ==========');
      }
      return;
    }
  }

  Future<void> _runTerminalBuild(
    BuildInfoDto buildInfoDto, {
    required void Function(EventMessageDto startMessage) onStart,
    required void Function(CommandOutputDto commandOutput) onData,
    required void Function(EventMessageDto doneMessage) onDone,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) async {
    try {
      final stream = await daemonClient.serverSse.request(
        '/build',
        queryParameters: buildInfoDto.toJson(),
      );
      var terminalReceived = false;
      await for (final chunk in stream) {
        DaemonApiException? terminalError;
        SseClient.parse(chunk, (event, data) {
          switch (event) {
            case EventType.START:
              onStart(EventMessageDto.fromJson(data));
            case EventType.DATA:
              onData(CommandOutputDto.fromJson(data));
            case EventType.DONE:
              terminalReceived = true;
              onDone(EventMessageDto.fromJson(data));
            case EventType.ERROR:
              terminalReceived = true;
              terminalError = DaemonApiException.fromResponse(
                statusCode: data['status'] as int?,
                body: {'error': data},
              );
          }
        });
        if (terminalError != null) throw terminalError!;
        if (terminalReceived) return;
      }
      if (!terminalReceived) {
        throw const SseProtocolException(
          'Build stream closed before a terminal done or error event',
        );
      }
    } catch (error, stackTrace) {
      final normalized = error is SseRequestException
          ? DaemonApiException.fromSseRequest(error)
          : error;
      if (onError != null) {
        onError(normalized, stackTrace);
        return;
      }
      if (identical(normalized, error)) rethrow;
      Error.throwWithStackTrace(normalized, stackTrace);
    }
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
        LogModule.server,
        'operation.error',
        detail: '$label: $message',
        level: Level.SEVERE,
      );
      return null;
    }
  }

  /// opentool server rm <server_id>
  Future<void> _handleRemove(ArgResults results) async {
    String? serverId = results.rest.isNotEmpty ? results.rest.first : null;
    if (serverId == null) {
      stderr.writeln("Missing <serverId>");
      stderr.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.remove} <serverId>",
      );
      exitCode = 2;
      return;
    }
    final result = await _runDaemonOperation(
      'Remove Server',
      () => daemonClient.deleteServerDetailed(serverId),
    );
    if (result == null) return;
    final artifactMessage = result.artifactRemoved
        ? 'artifact removed'
        : 'artifact retained because it is still referenced';
    stdout.writeln('Removed server: $serverId ($artifactMessage)');
    logger.log(
      LogModule.server,
      'remove.success',
      detail: 'serverId: $serverId',
    );
  }

  /// opentool server pull <namespace>/<name>:<version>
  Future<void> _handlePull(ArgResults results) async {
    String? rawReference = results.rest.isNotEmpty ? results.rest.first : null;
    if (rawReference == null) {
      stderr.writeln("Missing <namespace>/<name>:<version>");
      stderr.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.pull} <namespace>/<name>:<version> [--registry URL]",
      );
      exitCode = 2;
      return;
    }
    final ToolReference reference;
    final String registry;
    try {
      reference = ToolReference.parse(rawReference);
      final registryOption = results['registry'] as String?;
      registry =
          registries?.resolve(option: registryOption) ??
          normalizeRegistry(registryOption ?? officialRegistry);
    } on HubException catch (error) {
      stderr.writeln('Invalid pull request [${error.code}]: ${error.message}');
      exitCode = 2;
      return;
    }
    PullInfoDto pullInfo = PullInfoDto(
      registry: registry,
      namespace: reference.namespace,
      name: reference.name,
      version: reference.version,
      client: 'cli',
    );
    bool hasErrored = false;
    void reportError(Object error, StackTrace stackTrace) {
      if (hasErrored) return;
      hasErrored = true;
      exitCode = 1;
      final message = _formatSseError(error);
      stderr.writeln('Pull failed: $message');
      logger.log(
        LogModule.server,
        'pull.error',
        detail: 'ref: $reference registry: $registry error: $message',
        level: Level.SEVERE,
      );
    }

    try {
      await daemonClient.pullServer(
        pullInfo,
        onStart: (PullStartDto pullStart) {
          stdout.writeln("Pull ${pullStart.stage} - ${pullStart.ref}");
          logger.log(
            LogModule.server,
            'pull.start',
            detail: 'ref: ${pullStart.ref} registry: $registry',
          );
        },
        onDownload: (PullDownloadDto pullDownload) {
          final percent = pullDownload.percent;
          if (percent != null) {
            stdout.writeln("Pull ${pullDownload.stage} - $percent%");
          } else {
            stdout.writeln("Pull ${pullDownload.stage}");
          }
        },
        onDone: (PullDoneDto result) {
          stdout.writeln(
            "Pull finished - ${result.server.namespace}/${result.server.name}:${result.server.version} (${result.server.id})",
          );
          logger.log(
            LogModule.server,
            'pull.done',
            detail:
                'serverId: ${result.server.id} ref: ${result.server.namespace}/${result.server.name}:${result.server.version}',
          );
        },
        onPullError: (PullErrorDto error) {
          hasErrored = true;
          stderr.writeln(
            'Pull failed [${error.code}]: ${error.message}'
            '${error.requestId == null ? '' : ' (requestId: ${error.requestId})'}',
          );
          exitCode = 1;
        },
        onError: reportError,
      );
    } on SseRequestException catch (error, stackTrace) {
      reportError(error, stackTrace);
    } catch (error, stackTrace) {
      reportError(error, stackTrace);
    }
    if (hasErrored) {
      return;
    }
  }

  /// opentool server export <serverId|namespace/name:version|name[:version]> [--output <folder>]
  Future<void> _handleExport(ArgResults results) async {
    String? serverArg = results.rest.isNotEmpty ? results.rest.first : null;
    if (serverArg == null) {
      stderr.writeln(
        "Missing <serverId|namespace/name:version|name[:version]>",
      );
      stderr.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.export} <serverId|namespace/name:version|name[:version]> [--output <folder>]",
      );
      exitCode = 2;
      return;
    }
    String path = results['output'] as String;
    String absPath = PathUtil.absolute(path);
    final resolvedServerId = await _resolveServerId(serverArg);
    if (resolvedServerId == null) return;
    final serverIdDto = await _runDaemonOperation(
      'Export Server',
      () => daemonClient.exportServer(resolvedServerId, absPath),
    );
    if (serverIdDto == null) return;
    stdout.writeln("Export Finished - id: ${serverIdDto.id}, path: $absPath");
    logger.log(
      LogModule.server,
      'export.done',
      detail:
          'serverArg: $serverArg serverId: ${serverIdDto.id} path: $absPath',
    );
  }

  /// opentool server import [<file>]
  Future<void> _handleImport(ArgResults results) async {
    final path = results.rest.isNotEmpty
        ? results.rest.first
        : results['file'] as String;
    String absPath = PathUtil.absolute(path);
    final serverDto = await _runDaemonOperation(
      'Import Server',
      () => daemonClient.importServer(absPath),
    );
    if (serverDto == null) return;
    String title = "id\talias\tregistry\tnamespace\tname\tversion";
    String separator = "===================================";
    String line =
        "${serverDto.id}\t${serverDto.alias}\t${serverDto.registry}\t${serverDto.namespace}\t${serverDto.name}\t${serverDto.version}";
    stdout.writeln("$title\n$separator\n$line");
    logger.log(
      LogModule.server,
      'import.done',
      detail: 'serverId: ${serverDto.id} path: $absPath',
    );
  }

  /// opentool server alias <server_id> <alias>
  Future<void> _handleAlias(ArgResults results) async {
    String? serverId = results.rest.isNotEmpty ? results.rest[0] : null;
    String? newAlias = results.rest.length > 1 ? results.rest[1] : null;
    if (serverId == null || newAlias == null) {
      stderr.writeln("Missing <serverId> or <alias>");
      stderr.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.alias} <server_id> <alias>",
      );
      exitCode = 2;
      return;
    }

    final serverDto = await _runDaemonOperation(
      'Update Server alias',
      () => daemonClient.setAliasServer(serverId, newAlias),
    );
    if (serverDto == null) return;
    String title = "id\talias\tregistry\tnamespace\tname\tversion";
    String separator = "===================================";
    String line =
        "${serverDto.id}\t${serverDto.alias}\t${serverDto.registry}\t${serverDto.namespace}\t${serverDto.name}\t${serverDto.version}";
    stdout.writeln("$title\n$separator\n$line");
    logger.log(
      LogModule.server,
      'alias.success',
      detail: 'serverId: ${serverDto.id} alias: ${serverDto.alias}',
    );
  }

  Future<String?> _resolveServerId(String arg) async {
    final servers = await _runDaemonOperation(
      'Resolve Server',
      daemonClient.listServer,
    );
    if (servers == null) return null;
    final resolution = ServerReferenceResolver.resolve(servers, arg);
    if (resolution.serverId != null) return resolution.serverId;

    exitCode = 1;
    stderr.writeln('❌ ${resolution.error}');
    logger.log(
      LogModule.server,
      'export.resolve.miss',
      detail: 'arg: $arg',
      level: Level.WARNING,
    );
    return null;
  }
}

const _serverCommandSpecs = [
  SubCommandSpec(ServerCommandName.list, 'List OpenTool Servers', [
    CommandArgumentSpec(
      name: 'json',
      isFlag: true,
      description: 'Output stable JSON.',
    ),
  ]),
  SubCommandSpec(ServerCommandName.build, 'Build OpenTool Server', [
    CommandArgumentSpec(
      name: 'file',
      abbreviation: 'f',
      aliases: ['opentoolfile'],
      required: true,
      description: 'Path to Opentoolfile.',
      example: '--file ./Opentoolfile',
    ),
    CommandArgumentSpec(
      name: 'name',
      required: true,
      description: 'Server name.',
      example: '--name my-serve',
    ),
    CommandArgumentSpec(
      name: 'tag',
      abbreviation: 't',
      required: false,
      defaultValue: 'latest',
      description: 'Server version.',
      example: '--tag 1.0.0',
    ),
  ]),
  SubCommandSpec(ServerCommandName.remove, 'Remove an OpenTool Server', [
    CommandArgumentSpec(
      name: 'server-id',
      required: true,
      isPositional: true,
      description: 'Server ID to remove.',
    ),
  ]),
  SubCommandSpec(ServerCommandName.pull, 'Pull OpenTool Server from registry', [
    CommandArgumentSpec(
      name: 'server-ref',
      required: true,
      isPositional: true,
      description: 'Exact Hub reference, namespace/name:version.',
      example: 'litevar/tool:0.1.0',
    ),
    CommandArgumentSpec(
      name: 'registry',
      required: false,
      description: 'OpenTool Hub origin URL.',
      example: '--registry https://www.opentool-hub.com',
    ),
  ]),
  SubCommandSpec(
    ServerCommandName.export,
    'Export OpenTool Server to *.ots file',
    [
      CommandArgumentSpec(
        name: 'server-ref',
        required: true,
        isPositional: true,
        description:
            'Server ID, namespace/name:version, or unique name[:version] to export.',
      ),
      CommandArgumentSpec(
        name: 'output',
        abbreviation: 'o',
        required: false,
        defaultValue: './',
        description: 'Destination folder or file.',
        example: '--output ./export/',
      ),
    ],
  ),
  SubCommandSpec(
    ServerCommandName.import,
    'Import OpenTool Server from *.ots file',
    [
      CommandArgumentSpec(
        name: 'file',
        isPositional: true,
        fallbackOption: 'file',
        required: true,
        description: 'Path to export file.',
        example: './myserver.ots',
      ),
    ],
  ),
  SubCommandSpec(ServerCommandName.alias, 'Modify alias of OpenTool Server.', [
    CommandArgumentSpec(
      name: 'server-id',
      required: true,
      isPositional: true,
      description: 'Server ID.',
    ),
    CommandArgumentSpec(
      name: 'alias',
      required: true,
      isPositional: true,
      description: 'New alias.',
    ),
  ]),
];
