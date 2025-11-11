import 'package:args/args.dart';
import 'package:opentool_cli/opentool_cli.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';

Future<void> main(List<String> args) async {
  DaemonClient daemonClient = DaemonClient();
  ManageCommand manageCommand = ManageCommand(daemonClient);

  if(args.isNotEmpty && manageCommand.supports(args.first)) {
    ArgParser parser = ArgParser();
    manageCommand.configure(parser);
    try {
      // Let system command try handle args first
      await manageCommand.run(parser.parse(args));
      return;
    } on NotHandled {
      // Continue to subcommand registry
    }
  }
  final registry = CommandRegistry()
    ..register(ServerCommand(daemonClient))
    ..register(ToolCommand(daemonClient));

  await registry.run(args);
}