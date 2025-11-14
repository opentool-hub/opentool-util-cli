import 'package:args/args.dart';
import 'package:opentool_cli/opentool_cli.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:opentool_dart/opentool_dart.dart';

Future<void> main(List<String> args) async {
  String host = config.server?.host??HostType.LOCALHOST;
  int port = config.server?.port??DAEMON_DEFAULT_PORT;

  DaemonClient daemonClient = DaemonClient(host: host, port: port);
  ManageCommand manageCommand = ManageCommand(daemonClient);

  final expandedArgs = ShortcutExpander.expand(args);
  final effectiveArgs = expandedArgs;

  if (effectiveArgs.isNotEmpty && manageCommand.supports(effectiveArgs.first)) {
    ArgParser parser = ArgParser();
    manageCommand.configure(parser);
    try {
      // Let system command try handle args first
      await manageCommand.run(parser.parse(effectiveArgs));
      return;
    } on NotHandled {
      // Continue to subcommand registry
    }
  }
  final registry = CommandRegistry()
    ..register(ServerCommand(daemonClient))
    ..register(ToolCommand(daemonClient));

  await registry.run(effectiveArgs);
}
