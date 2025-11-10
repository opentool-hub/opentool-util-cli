import 'package:args/args.dart';
import 'package:opentool_cli/opentool_cli.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';

Future<void> main(List<String> args) async {
  DaemonClient daemonClient = DaemonClient();
  SystemCommand systemCommand = SystemCommand(daemonClient);

  if(args.isNotEmpty && systemCommand.supports(args.first)) {
    ArgParser parser = ArgParser();
    systemCommand.configure(parser);
    try {
      // Let system command try handle args first
      await systemCommand.run(parser.parse(args));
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