import 'package:args/args.dart';
import 'package:opentool_cli/opentool_cli.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';

Future<void> main(List<String> args) async {
  DaemonClient daemonClient = DaemonClient();
  final sys = SystemCommand(daemonClient);

  try {
    // Let system command try handle args first
    await sys.run(ArgParser().parse(args));
    return;
  } on NotHandled {
    // Continue to subcommand registry
  }
  final registry = CommandRegistry()
    ..register(ServerCommand(daemonClient))
    ..register(ToolCommand(daemonClient));

  await registry.run(args);
}