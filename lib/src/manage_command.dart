import 'dart:convert';
import 'dart:io';
import 'package:args/args.dart';
import 'package:crypto/crypto.dart';
import 'package:logging/logging.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'command.dart';
import 'daemon_compatibility.dart';
import 'daemon_error.dart';
import 'util/logger.dart';
import 'util/sudo_helper.dart';
import 'version.dart';

class ManageCommandName {
  static const String versionShort = '-v';
  static const String versionFlag = '--version';
  static const String version = 'version';
  static const String apiKey = 'api-key';
  static const String legacyApiKey = 'apikey';
  static const String helpShort = '-h';
  static const String help = '--help';
}

class ApiKeyCommandName {
  static const String create = 'create';
  static const String list = 'ls';
  static const String reveal = 'reveal';
  static const String delete = 'rm';
}

class ManageCommand implements Command {
  static const helpSection = CommandHelpSection('Management', [
    CommandHelpEntry('-v, --version', 'Show CLI version'),
    CommandHelpEntry('version', 'Show CLI and daemon compatibility'),
    CommandHelpEntry('api-key <subcommand>', 'Manage daemon API keys (sudo)'),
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
        firstArg == ManageCommandName.legacyApiKey ||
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
    if (args.isEmpty) {
      _printUsage();
      return;
    }

    final cmd = args.first;
    final rest = args.skip(1).toList();

    try {
      await _dispatch(cmd, rest);
    } on NotHandled {
      rethrow;
    } catch (error) {
      exitCode = 1;
      stderr.writeln('Management command failed: ${formatDaemonError(error)}');
      logger.log(
        LogModule.manage,
        'command.error',
        detail: 'command: $cmd error: $error',
        level: Level.SEVERE,
      );
    }
  }

  Future<void> _dispatch(String cmd, List<String> rest) async {
    switch (cmd) {
      case ManageCommandName.versionFlag:
      case ManageCommandName.versionShort:
        if (rest.isNotEmpty && !(rest.length == 1 && rest.single == '--json')) {
          _manageUsageError('unexpected argument "${rest.first}"');
          return;
        }
        _handleClientVersion();
        break;
      case ManageCommandName.version:
        if (rest.any(
          (arg) =>
              arg == ManageCommandName.help ||
              arg == ManageCommandName.helpShort,
        )) {
          _printVersionUsage();
          return;
        }
        if (rest.isNotEmpty && !(rest.length == 1 && rest.single == '--json')) {
          _manageUsageError('unexpected argument "${rest.first}"');
          return;
        }
        await _handleCombinedVersion();
        break;
      case ManageCommandName.apiKey:
      case ManageCommandName.legacyApiKey:
        await _handleApiKey(rest);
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

  void _printVersionUsage() {
    stdout.writeln(
      'Usage: ${CommandName.opentool} ${ManageCommandName.version} [--json]',
    );
  }

  void _manageUsageError(String message) {
    stderr.writeln('Invalid arguments: $message.');
    exitCode = 2;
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
      case ApiKeyCommandName.reveal:
        await _handleApiKeyReveal(rest);
        break;
      case ApiKeyCommandName.delete:
        await _handleApiKeyDelete(rest);
        break;
      default:
        stderr.writeln('Unknown api-key subcommand: $sub');
        _printApiKeyUsage();
        exitCode = 2;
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
      stderr.writeln('Invalid arguments: ${error.message}');
      _printApiKeyCreateUsage();
      exitCode = 2;
      return;
    }

    if (parsed['help'] == true) {
      _printApiKeyCreateUsage();
      return;
    }
    if (parsed.rest.isNotEmpty) {
      stderr.writeln(
        'Invalid arguments: unexpected argument "${parsed.rest.first}".',
      );
      _printApiKeyCreateUsage();
      exitCode = 2;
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
    final parser = ArgParser()
      ..addFlag('help', abbr: 'h', negatable: false)
      ..addFlag('show-secrets', negatable: false)
      ..addFlag('json', negatable: false);
    final ArgResults parsed;
    try {
      parsed = parser.parse(args);
    } on FormatException catch (error) {
      stderr.writeln('Invalid arguments: ${error.message}');
      _printApiKeyListUsage();
      exitCode = 2;
      return;
    }
    if (parsed['help'] == true) {
      _printApiKeyListUsage();
      return;
    }
    if (parsed.rest.isNotEmpty) {
      stderr.writeln(
        'Invalid arguments: unexpected argument "${parsed.rest.first}".',
      );
      _printApiKeyListUsage();
      exitCode = 2;
      return;
    }

    final sudoToken = await _issueSudoToken();
    if (sudoToken == null) return;

    final apiKeys = await daemonClient.listApiKeys(sudoToken: sudoToken);
    final showSecrets = parsed['show-secrets'] == true;
    if (parsed['json'] == true) {
      stdout.writeln(
        jsonEncode({
          'schemaVersion': 1,
          'apiKeys': [
            for (final key in apiKeys)
              {
                'name': key.name,
                'fingerprint': _apiKeyFingerprint(key.apiKey),
                'createdAt': key.createdAt.toIso8601String(),
                if (showSecrets) 'apiKey': key.apiKey,
              },
          ],
        }),
      );
      return;
    }
    if (apiKeys.isEmpty) {
      stdout.writeln('No API keys found.');
    } else {
      stdout.writeln(
        showSecrets
            ? 'name\tfingerprint\tapiKey\tcreatedAt'
            : 'name\tfingerprint\tcreatedAt',
      );
      stdout.writeln('================================');
      for (final key in apiKeys) {
        final fingerprint = _apiKeyFingerprint(key.apiKey);
        stdout.writeln(
          showSecrets
              ? '${key.name}\t$fingerprint\t${key.apiKey}\t${key.createdAt.toIso8601String()}'
              : '${key.name}\t$fingerprint\t${key.createdAt.toIso8601String()}',
        );
      }
    }
    logger.log(
      LogModule.manage,
      'apikey.list.result',
      detail: 'count: ${apiKeys.length}',
    );
  }

  Future<void> _handleApiKeyReveal(List<String> args) async {
    if (args.any(
      (arg) =>
          arg == ManageCommandName.help || arg == ManageCommandName.helpShort,
    )) {
      _printApiKeyRevealUsage();
      return;
    }
    if (args.length != 1) {
      stderr.writeln(
        args.isEmpty
            ? 'Invalid arguments: missing <key-ref>.'
            : 'Invalid arguments: unexpected argument "${args[1]}".',
      );
      _printApiKeyRevealUsage();
      exitCode = 2;
      return;
    }
    final sudoToken = await _issueSudoToken();
    if (sudoToken == null) return;
    final key = await _resolveApiKey(args.first, sudoToken);
    if (key == null) return;
    stdout.writeln(key.apiKey);
  }

  Future<void> _handleApiKeyDelete(List<String> args) async {
    if (args.isEmpty) {
      stderr.writeln('Invalid arguments: missing <key-ref>.');
      _printApiKeyDeleteUsage();
      exitCode = 2;
      return;
    }
    if (args.contains(ManageCommandName.help) ||
        args.contains(ManageCommandName.helpShort)) {
      _printApiKeyDeleteUsage();
      return;
    }
    if (args.length > 1) {
      stderr.writeln('Invalid arguments: unexpected argument "${args[1]}".');
      _printApiKeyDeleteUsage();
      exitCode = 2;
      return;
    }

    final sudoToken = await _issueSudoToken();
    if (sudoToken == null) return;
    final key = await _resolveApiKey(args.first, sudoToken);
    if (key == null) return;

    await daemonClient.deleteApiKey(sudoToken: sudoToken, apiKey: key.apiKey);
    final fingerprint = _apiKeyFingerprint(key.apiKey);
    stdout.writeln('Deleted API key: ${key.name} ($fingerprint)');
    logger.log(LogModule.manage, 'apikey.delete.success', detail: fingerprint);
  }

  Future<ApiKeyDto?> _resolveApiKey(String reference, String sudoToken) async {
    final keys = await daemonClient.listApiKeys(sudoToken: sudoToken);
    final matches = keys.where((key) {
      final fingerprint = _apiKeyFingerprint(key.apiKey);
      return key.apiKey == reference ||
          key.name == reference ||
          fingerprint == reference;
    }).toList();
    if (matches.length == 1) return matches.single;
    if (matches.isEmpty) {
      stderr.writeln('API key not found: $reference');
    } else {
      stderr.writeln('Ambiguous API key reference: $reference');
    }
    exitCode = 1;
    return null;
  }

  String _apiKeyFingerprint(String apiKey) =>
      sha256.convert(utf8.encode(apiKey)).toString().substring(0, 12);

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
      '  ${ApiKeyCommandName.reveal.padRight(8)}Reveal one daemon API key',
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
      'Usage: ${CommandName.opentool} ${ManageCommandName.apiKey} ${ApiKeyCommandName.list} [--show-secrets] [--json]',
    );
  }

  void _printApiKeyRevealUsage() {
    stdout.writeln(
      'Usage: ${CommandName.opentool} ${ManageCommandName.apiKey} ${ApiKeyCommandName.reveal} <key-ref>',
    );
  }

  void _printApiKeyDeleteUsage() {
    stdout.writeln(
      'Usage: ${CommandName.opentool} ${ManageCommandName.apiKey} ${ApiKeyCommandName.delete} <key-ref>',
    );
  }
}

/// Marker exception so main() knows "Manage layer didn't handle this → try next layer"
class NotHandled implements Exception {}
