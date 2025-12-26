import 'dart:io';
import 'package:args/args.dart';
import 'package:logging/logging.dart';
import 'package:opentool_cli/src/util/shell_prompt.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'command.dart';
import 'util/path_util.dart';
import 'util/logger.dart';

class ServerCommandName {
  static const String list = 'ls';
  static const String build = 'build';
  static const String remove = 'rm';
  static const String tag = 'tag';
  static const String pull = 'pull';
  static const String push = 'push';
  static const String export = 'export';
  static const String import = 'import';
  static const String alias = 'alias';
}

class ServerCommand implements Command {
  DaemonClient daemonClient;

  ServerCommand(this.daemonClient);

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
      case ServerCommandName.tag:
        await _handleTag(sub);
        break;
      case ServerCommandName.pull:
        await _handlePull(sub);
        break;
      case ServerCommandName.push:
        await _handlePush(sub);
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
      stdout.writeln('  ${spec.name.padRight(10)}${spec.description}');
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
      '\nRun "${CommandName.opentool} ${CommandName.server} <command> --help" for command details.',
    );
  }

  /// opentool server ls
  Future<void> _handleList(ArgResults results) async {
    List<OpenToolServerDto> serverDtoList = await daemonClient.listServer();

    String title = "id\talias\tregistry\trepo\tname\ttag";
    String separator = "===================================";
    List<String> lineList = [];

    serverDtoList.forEach((serverDto) {
      String id = serverDto.id;
      String alias = serverDto.alias;
      String registry = serverDto.registry;
      String repo = serverDto.repo;
      String name = serverDto.name;
      String tag = serverDto.tag;
      String line = "${id}\t${alias}\t${registry}\t${repo}\t${name}\t${tag}";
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

  /// opentool server build --opentoolfile <opentoolfile> --name <name> [--tag <tag>]
  Future<void> _handleBuild(ArgResults results) async {
    String opentoolfile = results['opentoolfile'] as String;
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
      await daemonClient.buildServer(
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

  String _formatSseError(Object error) {
    if (error is SseRequestException) {
      final body = error.body.trim().isEmpty ? '<no body>' : error.body.trim();
      return 'HTTP ${error.statusCode} $body';
    }
    return error.toString();
  }

  /// opentool server rm <server_id>
  Future<void> _handleRemove(ArgResults results) async {
    String? serverId = results.rest.isNotEmpty ? results.rest.first : null;
    if (serverId == null) {
      stdout.writeln("❌ Missing <serverId>");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.remove} <serverId>",
      );
      return;
    }
    await daemonClient.deleteServer(serverId);
    stdout.writeln('Removed server: $serverId');
    logger.log(
      LogModule.server,
      'remove.success',
      detail: 'serverId: $serverId',
    );
  }

  /// opentool server tag <server_id> <tag>
  Future<void> _handleTag(ArgResults results) async {
    String? serverId = results.rest.isNotEmpty ? results.rest[0] : null;
    String? tag = results.rest.length > 1 ? results.rest[1] : null;
    if (serverId == null || tag == null) {
      stdout.writeln("❌ Missing <serverId> or <tag>");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.tag} <serverId> <tag>",
      );
      return;
    }
    await daemonClient.tagServer(serverId, tag);
    stdout.writeln('Tagged server $serverId with tag: $tag');
    logger.log(
      LogModule.server,
      'tag.success',
      detail: 'serverId: $serverId tag: $tag',
    );
  }

  /// opentool server pull <name>[:<tag>]
  Future<void> _handlePull(ArgResults results) async {
    String? nameAndTag = results.rest.isNotEmpty ? results.rest.first : null;
    if (nameAndTag == null) {
      stdout.writeln("❌ Missing <name>[:<tag>]");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.pull} <name>[:<tag>]",
      );
      return;
    }
    String name = nameAndTag;
    String? tag = null;
    if (nameAndTag.contains(':')) {
      name = nameAndTag.split(':').first;
      tag = nameAndTag.split(':').last;
    }
    PullInfoDto pullInfo = PullInfoDto(name: name, tag: tag);
    bool hasErrored = false;
    void reportError(Object error, StackTrace stackTrace) {
      if (hasErrored) return;
      hasErrored = true;
      final message = _formatSseError(error);
      stderr.writeln('Pull failed: $message');
      logger.log(
        LogModule.server,
        'pull.error',
        detail: 'name: $name tag: $tag error: $message',
        level: Level.SEVERE,
      );
    }

    try {
      await daemonClient.pullServer(
        pullInfo,
        onStart: (PullStartDto pullStart) {
          final sizeInKB = pullStart.sizeByByte / 1024;
          stdout.writeln(
            "Pull Start - digest: ${pullStart.digest}, size: ${sizeInKB.toStringAsFixed(2)} KB",
          );
          logger.log(
            LogModule.server,
            'pull.start',
            detail: 'name: $name tag: $tag digest: ${pullStart.digest}',
          );
        },
        onDownload: (PullDownloadDto pullDownload) {
          stdout.writeln("Pull Progress - ${pullDownload.percent} % ");
        },
        onDone: (PullInfoDto pullInfo) {
          stdout.writeln("Pull Finished - ${pullInfo.name}:${pullInfo.tag}");
          logger.log(
            LogModule.server,
            'pull.done',
            detail: 'name: ${pullInfo.name} tag: ${pullInfo.tag}',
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
      return;
    }
  }

  /// opentool server push <server_id>
  Future<void> _handlePush(ArgResults results) async {
    String? serverId = results.rest.isNotEmpty ? results.rest.first : null;
    if (serverId == null) {
      stdout.writeln("❌ Missing <serverId>");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.push} <serverId>",
      );
      return;
    }
    bool hasErrored = false;
    void reportError(Object error, StackTrace stackTrace) {
      if (hasErrored) return;
      hasErrored = true;
      final message = _formatSseError(error);
      stderr.writeln('Push failed: $message');
      logger.log(
        LogModule.server,
        'push.error',
        detail: 'serverId: $serverId error: $message',
        level: Level.SEVERE,
      );
    }

    try {
      await daemonClient.pushServer(
        serverId,
        onStart: (PushStartDto pushStart) {
          stdout.writeln("Push Start - ${pushStart.digest}");
          logger.log(
            LogModule.server,
            'push.start',
            detail: 'serverId: $serverId digest: ${pushStart.digest}',
          );
        },
        onUpload: (PushUploadDto pushUpload) {
          stdout.writeln("Push Progress - ${pushUpload.percent} % ");
        },
        onDone: (ServerIdDto serverId) {
          stdout.writeln("Push Finished - ${serverId.id}");
          logger.log(
            LogModule.server,
            'push.done',
            detail: 'serverId: ${serverId.id}',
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
      return;
    }
  }

  /// opentool server export <server_id|name[:tag]> [--output <folder>]
  Future<void> _handleExport(ArgResults results) async {
    String? serverArg = results.rest.isNotEmpty ? results.rest.first : null;
    if (serverArg == null) {
      stdout.writeln("❌ Missing <serverId|name[:tag]>");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.export} <serverId|name[:tag]> [--output <folder>]",
      );
      return;
    }
    String path = results['output'] as String;
    String absPath = PathUtil.absolute(path);
    final resolvedServerId = await _resolveServerId(serverArg);
    if (resolvedServerId == null) return;
    ServerIdDto serverIdDto = await daemonClient.exportServer(
      resolvedServerId,
      absPath,
    );
    stdout.writeln("Export Finished - id: ${serverIdDto.id}, path: $absPath");
    logger.log(
      LogModule.server,
      'export.done',
      detail:
          'serverArg: $serverArg serverId: ${serverIdDto.id} path: $absPath',
    );
  }

  /// opentool server import [--file <file>]
  Future<void> _handleImport(ArgResults results) async {
    String path = results['file'] as String;
    String absPath = PathUtil.absolute(path);
    OpenToolServerDto serverDto = await daemonClient.importServer(absPath);
    String title = "id\talias\tregistry\trepo\tname\ttag";
    String separator = "===================================";
    String line =
        "${serverDto.id}\t${serverDto.alias}\t${serverDto.registry}\t${serverDto.repo}\t${serverDto.name}\t${serverDto.tag}";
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
      stdout.writeln("❌ Missing <serverId> or <alias>");
      stdout.writeln(
        "Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.alias} <server_id> <alias>",
      );
      return;
    }

    OpenToolServerDto serverDto = await daemonClient.setAliasServer(
      serverId,
      newAlias,
    );
    String title = "id\talias\tregistry\trepo\tname\ttag";
    String separator = "===================================";
    String line =
        "${serverDto.id}\t${serverDto.alias}\t${serverDto.registry}\t${serverDto.repo}\t${serverDto.name}\t${serverDto.tag}";
    stdout.writeln("$title\n$separator\n$line");
    logger.log(
      LogModule.server,
      'alias.success',
      detail: 'serverId: ${serverDto.id} alias: ${serverDto.alias}',
    );
  }

  Future<String?> _resolveServerId(String arg) async {
    final servers = await daemonClient.listServer();

    final direct = servers.where((s) => s.id == arg);
    if (direct.isNotEmpty) return direct.first.id;

    final parts = arg.split(':');
    final name = parts.first;
    final tag = parts.length > 1 && parts.last.isNotEmpty ? parts.last : NULL_TAG;
    final match = servers.where((s) => s.name == name && s.tag == tag);
    if (match.isNotEmpty) return match.first.id;

    stderr.writeln(
      '❌ No server found for "$arg". Use "opentool server ls" to list available servers.',
    );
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
  SubCommandSpec(ServerCommandName.list, 'List OpenTool Servers', []),
  SubCommandSpec(ServerCommandName.build, 'Build OpenTool Server', [
    CommandArgumentSpec(
      name: 'opentoolfile',
      required: true,
      description: 'Path to Opentoolfile.',
      example: '--opentoolfile ./Opentoolfile',
    ),
    CommandArgumentSpec(
      name: 'name',
      required: true,
      description: 'Server name.',
      example: '--name my-serve',
    ),
    CommandArgumentSpec(
      name: 'tag',
      required: false,
      defaultValue: 'latest',
      description: 'Server tag.',
      example: '--tag 1.0.0',
    ),
  ]),
  SubCommandSpec(ServerCommandName.remove, 'Remove an OpenTool Server', [
    CommandArgumentSpec(
      name: 'serverId',
      required: true,
      isPositional: true,
      description: 'Server ID to remove.',
    ),
  ]),
  SubCommandSpec(ServerCommandName.tag, 'Set tag for an OpenTool Server', [
    CommandArgumentSpec(
      name: 'serverId',
      required: true,
      isPositional: true,
      description: 'Server ID to tag.',
    ),
    CommandArgumentSpec(
      name: 'tag',
      required: true,
      isPositional: true,
      description: 'New tag.',
      example: '1.0.0',
    ),
  ]),
  SubCommandSpec(ServerCommandName.pull, 'Pull OpenTool Server from registry', [
    CommandArgumentSpec(
      name: 'name',
      required: true,
      isPositional: true,
      description: 'Full package name, name[:tag].',
      example: 'tool:0.1.0',
    ),
  ]),
  SubCommandSpec(ServerCommandName.push, 'Push OpenTool Server to Registry', [
    CommandArgumentSpec(
      name: 'id',
      required: true,
      isPositional: true,
      description: 'Server ID to push.',
    ),
  ]),
  SubCommandSpec(
    ServerCommandName.export,
    'Export OpenTool Server to *.ots file',
    [
      CommandArgumentSpec(
        name: 'id',
        required: true,
        isPositional: true,
        description: 'Server ID or name[:tag] to export.',
      ),
      CommandArgumentSpec(
        name: 'output',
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
        required: false,
        defaultValue: './server.ots',
        description: 'Path to export file.',
        example: '--file ./myserver.ots',
      ),
    ],
  ),
  SubCommandSpec(ServerCommandName.alias, 'Modify alias of OpenTool Server.', [
    CommandArgumentSpec(
      name: 'id',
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
