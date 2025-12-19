import 'dart:io';

import 'package:opentool_cli/opentool_cli.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:opentool_dart/opentool_client.dart';

Future<void> main(List<String> args) async {
  String host = config.server?.host ?? HostType.LOCALHOST;
  int port = config.server?.port ?? DAEMON_DEFAULT_PORT;

  DaemonClient daemonClient = DaemonClient(host: host, port: port);
  ManageCommand manageCommand = ManageCommand(daemonClient);

  final expandedArgs = ShortcutExpander.expand(args);
  final effectiveArgs = expandedArgs;

  if (effectiveArgs.isNotEmpty && manageCommand.supports(effectiveArgs.first)) {
    try {
      // Let system command try handle args first (manual parsing)
      await manageCommand.runRaw(effectiveArgs);
      return;
    } on NotHandled {
      // Continue to subcommand registry
    } on FormatException catch (error) {
      stderr.writeln('Invalid arguments: ${error.message}');
      exitCode = 64;
      return;
    }
  }
  final registry = CommandRegistry()
    ..register(ServerCommand(daemonClient))
    ..register(ToolCommand(daemonClient));

  await registry.run(effectiveArgs);
}
