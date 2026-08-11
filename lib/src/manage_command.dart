import 'dart:convert';
import 'dart:io';
import 'package:args/args.dart';
import 'package:logging/logging.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'command.dart';
import 'daemon_compatibility.dart';
import 'util/logger.dart';
import 'util/sudo_helper.dart';
import 'version.dart';

class ManageCommandName {
  static const String versionShort = '-v';
  static const String versionFlag = '--version';
  static const String version = 'version';
  static const String apiKey = 'apikey';
  static const String helpShort = '-h';
  static const String help = '--help';
}

class ApiKeyCommandName {
  static const String create = 'create';
  static const String list = 'ls';
  static const String delete = 'rm';
}

class ManageCommand implements Command {
  static const helpSection = CommandHelpSection('Management', [
    CommandHelpEntry('-v, --version', 'Show CLI version'),
    CommandHelpEntry('version', 'Show CLI and daemon compatibility'),
    CommandHelpEntry('apikey <subcommand>', 'Manage daemon API keys (sudo)'),
  ]);

  DaemonClient daemonClient;
  final String cliVersion;
  final SudoHelper _sudoHelper;

  ManageCommand(
    this.daemonClient, {
    this.cliVersion = opentoolCliVersion,
    SudoHelper? sudoHelper,
  }) : _sudoHelper = sudoHelper ?? SudoHelper();

  @override
  String get name => ''; // top-level, not a named command

  @override
  String get description => 'Version and daemon API key management';

  bool supports(String firstArg) {
    return firstArg == ManageCommandName.apiKey ||
        firstArg == ManageCommandName.version ||
        firstArg == ManageCommandName.versionFlag ||
        firstArg == ManageCommandName.versionShort;
  }

  @override
  void configure(ArgParser parser) {
    parser.addFlag(
      'version',
      abbr: 'v',
      negatable: false,
      help: 'Show version',
    );
    parser.addFlag('help', abbr: 'h', negatable: false, help: 'Show help');
  }

  @override
  Future<void> run(ArgResults results) async {
    await runRaw(results.arguments);
  }

  Future<void> runRaw(List<String> args) async {
    if (args.isEmpty ||
        args.contains(ManageCommandName.help) ||
        args.contains(ManageCommandName.helpShort)) {
      _printUsage();
      return;
    }

    final cmd = args.first;

    switch (cmd) {
      case ManageCommandName.versionFlag:
      case ManageCommandName.versionShort:
        _handleClientVersion();
        break;
      case ManageCommandName.version:
        await _handleCombinedVersion();
        break;
      case ManageCommandName.apiKey:
        await _handleApiKey(args.skip(1).toList());
        break;
      default:
        // Not system command → pass-through to registry
        throw NotHandled();
    }
  }

  void _printUsage() {
    stdout.writeln('Usage: ${CommandName.opentool} <command> [options]');
    stdout.writeln('');
    stdout.writeln('Manage Commands:');
    stdout.writeln(
      '  ${ManageCommandName.versionShort}, ${ManageCommandName.versionFlag}    Show CLI version',
    );
    stdout.writeln(
      '  ${ManageCommandName.version.padRight(17)}Show CLI and daemon compatibility',
    );
    stdout.writeln(
      '  ${ManageCommandName.apiKey} <subcommand>  Manage daemon API keys (sudo)',
    );
    stdout.writeln('');

    stdout.writeln(
      'Run "${CommandName.opentool} ${CommandName.server} --help" or "${CommandName.opentool} ${CommandName.tool} --help" for subcommands.',
    );
  }

  Map<String, dynamic> _clientVersionJson() => {
    'name': opentoolCliName,
    'version': cliVersion,
  };

  /// opentool -v, --version
  void _handleClientVersion() {
    final result = _clientVersionJson();
    stdout.writeln(jsonEncode(result));
    logger.log(
      LogModule.manage,
      'version.client.result',
      detail: result.toString(),
    );
  }

  /// opentool version
  Future<void> _handleCombinedVersion() async {
    final result = <String, dynamic>{'client': _clientVersionJson()};

    try {
      final daemonVersion = await daemonClient.getVersion();
      final report = DaemonCompatibility.evaluate(
        daemonVersion,
        capabilities: DaemonCompatibility.allRequiredCapabilities,
      );
      result['daemon'] = daemonVersion.toJson();
      result['compatibility'] = {'daemonReachable': true, ...report.toJson()};
      if (!report.compatible) exitCode = 1;
    } catch (error) {
      result['daemon'] = null;
      result['compatibility'] = {
        'daemonReachable': false,
        'compatible': false,
        'minimumApiVersion': DaemonCompatibility.minimumApiVersion,
        'requiredCapabilities': DaemonCompatibility.allRequiredCapabilities,
        'missingCapabilities': null,
        'error': 'Failed to query OpenTool daemon: $error',
      };
      exitCode = 1;
    }

    stdout.writeln(jsonEncode(result));
    logger.log(
      LogModule.manage,
      'version.combined.result',
      detail: result.toString(),
    );
  }

  Future<void> _handleApiKey(List<String> args) async {
    if (args.isEmpty ||
        args.contains(ManageCommandName.help) ||
        args.contains(ManageCommandName.helpShort)) {
      _printApiKeyUsage();
      return;
    }

    final sub = args.first;
    final rest = args.skip(1).toList();

    switch (sub) {
      case ApiKeyCommandName.create:
        await _handleApiKeyCreate(rest);
        break;
      case ApiKeyCommandName.list:
        await _handleApiKeyList(rest);
        break;
      case ApiKeyCommandName.delete:
        await _handleApiKeyDelete(rest);
        break;
      default:
        stdout.writeln('Unknown apikey subcommand: $sub');
        _printApiKeyUsage();
    }
  }

  Future<void> _handleApiKeyCreate(List<String> args) async {
    final parser = ArgParser()
      ..addFlag('help', abbr: 'h', negatable: false, help: 'Show help')
      ..addOption(
        'name',
        abbr: 'n',
        help: 'Human friendly label for this API key',
      );

    ArgResults parsed;
    try {
      parsed = parser.parse(args);
    } on FormatException catch (error) {
      stdout.writeln('❌ ${error.message}');
      _printApiKeyCreateUsage();
      return;
    }

    if (parsed['help'] == true) {
      _printApiKeyCreateUsage();
      return;
    }

    final sudoToken = await _issueSudoToken();
    if (sudoToken == null) return;

    final name = (parsed['name'] as String?)?.trim();
    final apiKey = await daemonClient.createApiKey(
      sudoToken: sudoToken,
      name: name == null || name.isEmpty ? null : name,
    );

    stdout.writeln(
      'Created API key "${apiKey.name}": ${apiKey.apiKey} (createdAt: ${apiKey.createdAt.toIso8601String()})',
    );
    logger.log(
      LogModule.manage,
      'apikey.create.success',
      detail: 'name: ${apiKey.name}',
    );
  }

  Future<void> _handleApiKeyList(List<String> args) async {
    if (args.isNotEmpty &&
        (args.contains(ManageCommandName.help) ||
            args.contains(ManageCommandName.helpShort))) {
      _printApiKeyListUsage();
      return;
    }

    final sudoToken = await _issueSudoToken();
    if (sudoToken == null) return;

    final apiKeys = await daemonClient.listApiKeys(sudoToken: sudoToken);
    if (apiKeys.isEmpty) {
      stdout.writeln('No API keys found.');
    } else {
      stdout.writeln('name\tapiKey\tcreatedAt');
      stdout.writeln('================================');
      for (final key in apiKeys) {
        stdout.writeln(
          '${key.name}\t${key.apiKey}\t${key.createdAt.toIso8601String()}',
        );
      }
    }
    logger.log(
      LogModule.manage,
      'apikey.list.result',
      detail: 'count: ${apiKeys.length}',
    );
  }

  Future<void> _handleApiKeyDelete(List<String> args) async {
    if (args.isEmpty) {
      stdout.writeln('❌ Missing <apiKey> argument');
      _printApiKeyDeleteUsage();
      return;
    }
    if (args.contains(ManageCommandName.help) ||
        args.contains(ManageCommandName.helpShort)) {
      _printApiKeyDeleteUsage();
      return;
    }

    final apiKey = args.first;
    final sudoToken = await _issueSudoToken();
    if (sudoToken == null) return;

    await daemonClient.deleteApiKey(sudoToken: sudoToken, apiKey: apiKey);
    stdout.writeln('Deleted API key: $apiKey');
    logger.log(LogModule.manage, 'apikey.delete.success', detail: apiKey);
  }

  Future<String?> _issueSudoToken() async {
    try {
      return await _sudoHelper.issueToken();
    } on SudoRequiredException catch (error) {
      stderr.writeln('❌ ${error.message}');
      stderr.writeln('Please re-run this command with sudo privileges.');
      logger.log(
        LogModule.manage,
        'sudo.missing',
        detail: error.message,
        level: Level.WARNING,
      );
    } catch (error) {
      stderr.writeln('Failed to acquire sudo token: $error');
      logger.log(
        LogModule.manage,
        'sudo.token.error',
        detail: error.toString(),
        level: Level.SEVERE,
      );
    }
    return null;
  }

  void _printApiKeyUsage() {
    stdout.writeln(
      'Usage: ${CommandName.opentool} ${ManageCommandName.apiKey} <subcommand>',
    );
    stdout.writeln(
      '  ${ApiKeyCommandName.create.padRight(8)}Create a daemon API key',
    );
    stdout.writeln(
      '  ${ApiKeyCommandName.list.padRight(8)}List daemon API keys',
    );
    stdout.writeln(
      '  ${ApiKeyCommandName.delete.padRight(8)}Delete a daemon API key',
    );
  }

  void _printApiKeyCreateUsage() {
    stdout.writeln(
      'Usage: ${CommandName.opentool} ${ManageCommandName.apiKey} ${ApiKeyCommandName.create} [--name <label>]',
    );
  }

  void _printApiKeyListUsage() {
    stdout.writeln(
      'Usage: ${CommandName.opentool} ${ManageCommandName.apiKey} ${ApiKeyCommandName.list}',
    );
  }

  void _printApiKeyDeleteUsage() {
    stdout.writeln(
      'Usage: ${CommandName.opentool} ${ManageCommandName.apiKey} ${ApiKeyCommandName.delete} <apiKey>',
    );
  }
}

/// Marker exception so main() knows "Manage layer didn't handle this → try next layer"
class NotHandled implements Exception {}
