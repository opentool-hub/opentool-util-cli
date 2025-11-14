import 'dart:io';
import 'package:args/args.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'command.dart';
import 'util/logger.dart';

class ManageCommandName {
  static const String versionShort = '-v';
  static const String version = '--version';
  static const String login = 'login';
  static const String logout = 'logout';
  static const String whoami = 'whoami';
  static const String helpShort = '-h';
  static const String help = '--help';
}

class ManageCommand implements Command {
  DaemonClient daemonClient;

  ManageCommand(this.daemonClient);

  @override
  String get name => ''; // top-level, not a named command

  @override
  String get description => 'Manage Commands (login, logout, etc)';

  bool supports(String firstArg) {
    return firstArg == ManageCommandName.login ||
        firstArg == ManageCommandName.logout ||
        firstArg == ManageCommandName.whoami ||
        firstArg == ManageCommandName.version ||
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
    final args = results.arguments;

    if (args.isEmpty ||
        args.contains(ManageCommandName.help) ||
        args.contains(ManageCommandName.helpShort)) {
      _printUsage();
      return;
    }

    final cmd = args.first;

    switch (cmd) {
      case ManageCommandName.version:
      case ManageCommandName.versionShort:
        await _handleVersion();
        break;
      case ManageCommandName.login:
        await _handleLogin(args.skip(1).toList());
        break;
      case ManageCommandName.logout:
        await _handleLogout();
        break;
      case ManageCommandName.whoami:
        await _handleWhoami();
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
      '  ${ManageCommandName.versionShort}, ${ManageCommandName.version}    Show version',
    );
    stdout.writeln(
      '  ${ManageCommandName.login} <registry>/<username>   Login to registry',
    );
    stdout.writeln(
      '  ${ManageCommandName.whoami}       Show current logged user',
    );
    stdout.writeln('  ${ManageCommandName.logout}       Logout current user');
    stdout.writeln('');

    stdout.writeln(
      'Run "${CommandName.opentool} ${CommandName.server} --help" or "${CommandName.opentool} ${CommandName.tool} --help" for subcommands.',
    );
  }

  /// opentool -v, --version
  Future<void> _handleVersion() async {
    VersionDto versionDto = await daemonClient.getVersion();
    stdout.writeln('${versionDto.toJson()}');
    logger.log(
      LogModule.manage,
      'version.result',
      detail: versionDto.toJson().toString(),
    );
  }

  /// opentool login <registry>/<username>
  /// Default registry `opentool-hub.com`
  Future<void> _handleLogin(List<String> args) async {
    if (args.isEmpty) {
      stdout.writeln(
        'Usage: ${CommandName.opentool} ${ManageCommandName.login} <registry>/<username>',
      );
      logger.log(
        LogModule.manage,
        'login.missing-args',
        detail: 'rawArgs: ${args.join(' ')}',
      );
      return;
    }

    String registry = NULL_REGISTRY;
    String username = args.first;

    if (args.first.contains('/')) {
      List<String> parts = args.first.split('/');
      registry = parts.first;
      username = parts.sublist(1).join('/');
    }
    stdout.write('Password: ');
    stdin.echoMode = false; // Disable echo
    String? password = stdin.readLineSync();
    stdin.echoMode = true; // Enable echo
    LoginInfoDto loginInfoDto = LoginInfoDto(
      registry: registry,
      username: username,
      password: password ?? "",
    );
    LoginResultDto loginResultDto = await daemonClient.loginHub(loginInfoDto);
    stdout.writeln('Login Successfully: ${loginResultDto.toJson()}');
    logger.log(
      LogModule.manage,
      'login.success',
      detail: 'registry: $registry, username: $username',
    );
  }

  /// opentool whoami
  Future<void> _handleWhoami() async {
    UserInfoDto userInfo = await daemonClient.userHub();
    stdout.writeln('${userInfo.toJson()}');
    logger.log(
      LogModule.manage,
      'whoami.result',
      detail: userInfo.toJson().toString(),
    );
  }

  /// opentool logout
  Future<void> _handleLogout() async {
    UserInfoDto userInfo = await daemonClient.logoutHub();
    stdout.writeln('Logout Successfully: ${userInfo.toJson()}');
    logger.log(
      LogModule.manage,
      'logout.success',
      detail: userInfo.toJson().toString(),
    );
  }
}

/// Marker exception so main() knows "Manage layer didn't handle this → try next layer"
class NotHandled implements Exception {}
