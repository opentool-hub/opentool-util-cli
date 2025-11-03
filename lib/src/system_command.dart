import 'dart:io';
import 'package:args/args.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'command.dart';

class SystemCommandName {
  static const String versionShort = '-v';
  static const String version = '--version';
  static const String login = 'login';
  static const String logout = 'logout';
  static const String whoami = 'whoami';
  static const String helpShort = '-h';
  static const String help = '--help';
}

class SystemCommand  implements Command {
  DaemonClient daemonClient;

  SystemCommand(this.daemonClient);

  @override
  String get name => ''; // top-level, not a named command

  @override
  String get description => 'System Commands (login, logout, etc)';

  @override
  void configure(ArgParser parser) {
    parser
      ..addFlag('version', abbr: 'v', negatable: false, help: 'Show version')
      ..addFlag('help', abbr: 'h', negatable: false, help: 'Show help');
  }

  @override
  Future<void> run(ArgResults results) async {
    final args = results.arguments;

    if (args.isEmpty || args.contains(SystemCommandName.help) || args.contains(SystemCommandName.helpShort)) {
      _printUsage();
      return;
    }

    final cmd = args.first;

    switch (cmd) {
      case SystemCommandName.version:
      case SystemCommandName.versionShort: await _handleVersion(); break;
      case SystemCommandName.login: await _handleLogin(args.skip(1).toList()); break;
      case SystemCommandName.logout: await _handleLogout(); break;
      case SystemCommandName.whoami: await _handleWhoami(); break;
      default:
      // Not system command → pass-through to registry
        throw NotHandled();
    }
  }

  void _printUsage() {
    stdout.writeln('Usage: ${CommandName.opentool} <command> [options]');
    stdout.writeln('');
    stdout.writeln('System Commands:');
    stdout.writeln('  ${SystemCommandName.versionShort}, ${SystemCommandName.version}    Show version');
    stdout.writeln('  ${SystemCommandName.login} <registry>/<username>   Login to registry');
    stdout.writeln('  ${SystemCommandName.whoami}       Show current logged user');
    stdout.writeln('  ${SystemCommandName.logout}       Logout current user');
    stdout.writeln('');

    stdout.writeln('Run "${CommandName.opentool} ${CommandName.server} --help" or "${CommandName.opentool} ${CommandName.tool} --help" for subcommands.');
  }
  /// opentool -v, --version
  Future<void> _handleVersion() async {
    VersionDto versionDto = await daemonClient.getVersion();
    stdout.writeln('${versionDto.toJson()}');
  }

  /// opentool login <registry>/<username>
  /// Default registry `opentool-hub.com`
  Future<void> _handleLogin(List<String> args) async {
    if (args.isEmpty) {
      stdout.writeln('Usage: ${CommandName.opentool} ${SystemCommandName.login} <registry>/<username>');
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
    stdin.echoMode = false;  // Disable echo
    String? password = stdin.readLineSync();
    stdin.echoMode = true;   // Enable echo
    LoginInfoDto loginInfoDto = LoginInfoDto(registry: registry, username: username, password: password??"");
    LoginResultDto loginResultDto = await daemonClient.loginHub(loginInfoDto);
    stdout.writeln('Login Successfully: ${loginResultDto.toJson()}');
  }

  /// opentool whoami
  Future<void> _handleWhoami() async {
    UserInfoDto userInfo = await daemonClient.userHub();
    stdout.writeln('${userInfo.toJson()}');
  }

  /// opentool logout
  Future<void> _handleLogout() async {
    UserInfoDto userInfo = await daemonClient.logoutHub();
    stdout.writeln('Logout Successfully: ${userInfo.toJson()}');
  }
}

/// Marker exception so main() knows "System didn't handle this → try next layer"
class NotHandled implements Exception {}


// class SystemCommand implements Command {
//   DaemonClient daemonClient;
//
//   SystemCommand(this.daemonClient);
//
//   @override
//   String get name => 'server';
//
//   @override
//   String get description => 'OpenTool Server <command>';
//
//   @override
//   void configure(ArgParser parser) {
//     parser.addCommand(SystemCommandName.version);
//     parser.addCommand(SystemCommandName.login);
//     parser.addCommand(SystemCommandName.whoami);
//     parser.addCommand(SystemCommandName.logout);
//   }
//
//   @override
//   Future<void> run(ArgResults results) async {
//     final sub = results.command;
//     if (sub == null) {
//       _printUsage();
//       return;
//     }
//
//     switch (sub.name) {
//       case SystemCommandName.version: await _handleVersion(sub); break;
//       case SystemCommandName.login: await _handleLogin(sub); break;
//       case SystemCommandName.whoami: await _handleWhoami(sub); break;
//       case SystemCommandName.logout: await _handleLogout(sub); break;
//       default: _printUsage();
//     }
//   }
//
//   void _printUsage() {
//     print('Usage: opentool <command>');
//     print('  ${SystemCommandName.version}   Show OpenTool Daemon Version');
//     print('  ${SystemCommandName.login}  Login to OpenTool Hub');
//     print('  ${SystemCommandName.whoami}   Show Current OpenTool Hub User');
//     print('  ${SystemCommandName.logout}  Clear OpenTool Hub User Information');
//   }
//
//   /// opentool -v, --version
//   Future<void> _handleVersion(ArgResults results) async {
//     VersionDto versionDto = await daemonClient.getVersion();
//     stdout.writeln('${versionDto.toJson()}');
//   }
//
//   /// opentool login <registry>/<username>
//   /// Default registry `opentool-hub.com`
//   Future<void> _handleLogin(ArgResults results) async {
//     String username = results['username'];
//     stdin.echoMode = false;  // Disable echo
//     String? password = stdin.readLineSync();
//     stdin.echoMode = true;   // Enable echo
//     LoginInfoDto loginInfoDto = LoginInfoDto(username: username, password: password??"");
//     LoginResultDto loginResultDto = await daemonClient.loginHub(loginInfoDto);
//     stdout.writeln('Login Successfully: ${loginResultDto.toJson()}');
//   }
//
//   /// opentool whoami
//   Future<void> _handleWhoami(ArgResults results) async {
//     UserInfoDto userInfo = await daemonClient.userHub();
//     stdout.writeln('${userInfo.toJson()}');
//   }
//
//   /// opentool logout
//   Future<void> _handleLogout(ArgResults results) async {
//     UserInfoDto userInfo = await daemonClient.logoutHub();
//     stdout.writeln('Logout Successfully: ${userInfo.toJson()}');
//   }
// }