import 'package:args/args.dart';
import 'package:logging/logging.dart';
import 'package:opentool_cli/opentool_cli.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';

Future<void> main(List<String> args) async {

  logger = ToolLogger(Level.INFO);

  DaemonClient daemonClient = DaemonClient();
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
