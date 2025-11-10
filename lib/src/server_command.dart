import 'dart:io';
import 'package:args/args.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'command.dart';
import 'util/path_util.dart';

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
  String get description => '${CommandName.opentool} ${CommandName.server} <command>';

  @override
  void configure(ArgParser parser) {
    parser.addFlag('help', abbr: 'h', negatable: false, help: 'Show help for server commands');
    ArgParser add(ArgParser sub) {
      sub.addFlag('help', abbr: 'h', negatable: false, help: 'Show help');
      return sub;
    }
    parser.addCommand(ServerCommandName.list, add(ArgParser()));
    parser.addCommand(ServerCommandName.build, add(ArgParser()));
    parser.addCommand(ServerCommandName.remove, add(ArgParser()));
    parser.addCommand(ServerCommandName.tag, add(ArgParser()));
    parser.addCommand(ServerCommandName.pull, add(ArgParser()));
    parser.addCommand(ServerCommandName.push, add(ArgParser()));
    parser.addCommand(ServerCommandName.export, add(ArgParser()));
    parser.addCommand(ServerCommandName.import, add(ArgParser()));
    parser.addCommand(ServerCommandName.alias, add(ArgParser()));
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
      case ServerCommandName.list: await _handleList(sub); break;
      case ServerCommandName.build: await _handleBuild(sub); break;
      case ServerCommandName.remove: await _handleRemove(sub); break;
      case ServerCommandName.tag: await _handleTag(sub); break;
      case ServerCommandName.pull: await _handlePull(sub); break;
      case ServerCommandName.push: await _handlePush(sub); break;
      case ServerCommandName.export: await _handleExport(sub); break;
      case ServerCommandName.import: await _handleImport(sub); break;
      case ServerCommandName.alias: await _handleAlias(sub); break;
      default: _printUsage();
    }
  }

  void _printUsage() {
    print('Usage: ${CommandName.opentool} ${CommandName.server} <command>');
    for (final spec in _serverCommandSpecs) {
      stdout.writeln('  ${spec.name.padRight(10)}${spec.description}');
      if (spec.args.isNotEmpty) {
        for (final arg in spec.args) {
          final flag = arg.isPositional ? '<${arg.name}>'.padRight(18) : ('--${arg.name}').padRight(18);
          final req = ('(${arg.required ? "required" : "optional"})').padRight(12);
          final desc = arg.description.padRight(28);
          final example = arg.example != null ? 'e.g. ${arg.example}' : '';

          stdout.writeln('    $flag $req $desc $example');
        }
        stdout.writeln('');
      }
    }

    stdout.writeln('\nRun "${CommandName.opentool} ${CommandName.server} <command> --help" for command details.');
  }

  /// opentool server ls
  Future<void> _handleList(ArgResults results) async {
    List<OpenToolServerDto> serverDtoList= await daemonClient.listServer();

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
  }

  /// opentool server build --opentoolfile <opentoolfile> --name <name> [--tag <tag>]
  Future<void> _handleBuild(ArgResults results) async {
    String opentoolfile = results['opentoolfile'] as String;
    String name = results['name'] as String;
    String? tag = results['tag'] as String?;

    String opentoolfilePath = PathUtil.absolute(opentoolfile);

    BuildInfoDto buildInfoDto = BuildInfoDto(opentoolfile: opentoolfilePath, name: name, tag: tag??NULL_TAG);
    await daemonClient.buildServer(buildInfoDto,
      onStart: (EventMessageDto startMessage) {
        stdout.writeln("Build Start - ${startMessage.message}");
      },
      onData: (CommandOutputDto dataMessage) {
        stdout.write("Execute - ${dataMessage.output}");
        stdout.writeln("Output - ${dataMessage.output}");
      },
      onDone: (EventMessageDto doneMessage) {
        stdout.writeln("Build Finished - ${doneMessage.message}");
      });
  }

  /// opentool server rm <server_id>
  Future<void> _handleRemove(ArgResults results) async {
    String? serverId = results.rest.isNotEmpty ? results.rest.first : null;
    if (serverId == null) {
      stdout.writeln("❌ Missing <serverId>");
      stdout.writeln("Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.remove} <serverId>");
      return;
    }
    await daemonClient.deleteServer(serverId);
  }

  /// opentool server tag <server_id> <tag>
  Future<void> _handleTag(ArgResults results) async {
    String? serverId = results.rest.isNotEmpty ? results.rest[0] : null;
    String? tag = results.rest.isNotEmpty ? results.rest[1] : null;
    if (serverId == null || tag == null) {
      stdout.writeln("❌ Missing <serverId> or <tag>");
      stdout.writeln("Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.tag} <serverId> <tag>");
      return;
    }
    await daemonClient.tagServer(serverId, tag);
  }

  /// opentool server pull <name>[:<tag>]
  Future<void> _handlePull(ArgResults results) async {
    String? nameAndTag = results.rest.isNotEmpty ? results.rest.first : null;
    if (nameAndTag == null) {
      stdout.writeln("❌ Missing <name>[:<tag>]");
      stdout.writeln("Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.pull} <name>[:<tag>]");
      return;
    }
    String name = nameAndTag;
    String? tag = null;
    if (nameAndTag.contains(':')) {
      name = nameAndTag.split(':').first;
      tag = nameAndTag.split(':').last;
    }
    PullInfoDto pullInfo = PullInfoDto(name: name, tag: tag);
    await daemonClient.pullServer(pullInfo,
      onStart: (PullStartDto pullStart) {
        final sizeInKB = pullStart.sizeByByte / 1024;
        stdout.writeln("Pull Start - digest: ${pullStart.digest}, size: ${sizeInKB.toStringAsFixed(2)} KB");
      },
      onDownload: (PullDownloadDto pullDownload) {
        stdout.writeln("Pull Progress - ${pullDownload.percent} % ");
      },
      onDone: (PullInfoDto pullInfo) {
        stdout.writeln("Pull Finished - ${pullInfo.name}:${pullInfo.tag}");
      });
  }

  /// opentool server push <server_id>
  Future<void> _handlePush(ArgResults results) async {
    String? serverId = results.rest.isNotEmpty ? results.rest.first : null;
    if (serverId == null) {
      stdout.writeln("❌ Missing <serverId>");
      stdout.writeln("Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.push} <serverId>");
      return;
    }
    await daemonClient.pushServer(serverId,
      onStart: (PushStartDto pushStart) {
        stdout.writeln("Push Start - ${pushStart.digest}");
      },
      onUpload: (PushUploadDto pushUpload) {
        stdout.writeln("Push Progress - ${pushUpload.percent} % ");
      },
      onDone: (ServerIdDto serverId) {
        stdout.writeln("Push Finished - ${serverId.id}");
      }
    );
  }

  /// opentool server export <server_id> [--output <folder>]
  Future<void> _handleExport(ArgResults results) async {
    String? serverId = results.rest.isNotEmpty ? results.rest.first : null;
    if (serverId == null) {
      stdout.writeln("❌ Missing <serverId>");
      stdout.writeln("Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.export} <serverId> [--output <folder>]");
      return;
    }
    String path = results['output'] as String;
    String absPath = PathUtil.absolute(path);
    ServerIdDto serverIdDto = await daemonClient.exportServer(serverId, absPath);
    stdout.writeln("Export Finished - id: ${serverIdDto.id}, path: $absPath");
  }

  /// opentool server import [--file <file>]
  Future<void> _handleImport(ArgResults results) async {
    String path = results['file'] as String;
    String absPath = PathUtil.absolute(path);
    OpenToolServerDto serverDto = await daemonClient.importServer(absPath);
    String title = "id\talias\tregistry\trepo\tname\ttag";
    String separator = "===================================";
    String line = "${serverDto.id}\t${serverDto.alias}\t${serverDto.registry}\t${serverDto.repo}\t${serverDto.name}\t${serverDto.tag}";
    stdout.writeln("$title\n$separator\n$line");
  }

  /// opentool server alias <server_id> <alias>
  Future<void> _handleAlias(ArgResults results) async {
    String? serverId = results.rest.isNotEmpty ? results.rest[0] : null;
    String? newAlias = results.rest.isNotEmpty ? results.rest[1] : null;
    if (serverId == null || newAlias == null) {
      stdout.writeln("❌ Missing <serverId> or <alias>");
      stdout.writeln("Usage: ${CommandName.opentool} ${CommandName.server} ${ServerCommandName.alias} <server_id> <alias>");
      return;
    }

    OpenToolServerDto serverDto = await daemonClient.setAliasServer(serverId, newAlias);
    String title = "id\talias\tregistry\trepo\tname\ttag";
    String separator = "===================================";
    String line = "${serverDto.id}\t${serverDto.alias}\t${serverDto.registry}\t${serverDto.repo}\t${serverDto.name}\t${serverDto.tag}";
    stdout.writeln("$title\n$separator\n$line");
  }
}

const _serverCommandSpecs = [
  SubCommandSpec(ServerCommandName.list, 'List OpenTool Servers', [],),
  SubCommandSpec(ServerCommandName.build, 'Build OpenTool Server',
    [
      CommandArgumentSpec(name: 'opentoolfile', required: true, description: 'Path to Opentoolfile.', example: '--opentoolfile ./Opentoolfile',),
      CommandArgumentSpec(name: 'name', required: true, description: 'Server name.', example: '--name my-serve',),
      CommandArgumentSpec(name: 'tag', required: false, defaultValue: 'latest', description: 'Server tag.', example: '--tag 1.0.0',)
    ],
  ),
  SubCommandSpec(ServerCommandName.pull, 'Pull OpenTool Server from registry',
    [
      CommandArgumentSpec(name: 'name', required: true, isPositional:true, description: 'Full package name, name[:tag].', example: 'tool:0.1.0',),
    ],
  ),
  SubCommandSpec(ServerCommandName.push, 'Push OpenTool Server to Registry',
    [
      CommandArgumentSpec(name: 'id', required: true, isPositional:true, description: 'Server ID to push.',),
    ],
  ),
  SubCommandSpec(ServerCommandName.export, 'Export OpenTool Server to *.ots file',
    [
      CommandArgumentSpec(name: 'id', required: true, isPositional:true, description: 'Server ID to export.',),
      CommandArgumentSpec(name: 'output', required: false, defaultValue: './', description: 'Destination folder or file.', example: '--output ./export/',),
    ],
  ),
  SubCommandSpec(ServerCommandName.import, 'Import OpenTool Server from *.ots file',
    [
      CommandArgumentSpec(name: 'file', required: false, defaultValue: './server.ots', description: 'Path to export file.', example: '--file ./myserver.ots',),
    ],
  ),
  SubCommandSpec(ServerCommandName.alias, 'Modify alias of OpenTool Server.',
    [
      CommandArgumentSpec(name: 'id', required: true, isPositional:true, description: 'Server ID.',),
      CommandArgumentSpec(name: 'alias', required: true, isPositional:true, description: 'New alias.',),
    ],
  ),
];