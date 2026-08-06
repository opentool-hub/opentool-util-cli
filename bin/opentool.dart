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
      exitCode = 2;
      return;
    }
  }
  final hubConfig = HubConfigStore.system();
  final hubContext = HubCommandContext(
    config: hubConfig,
    registries: RegistryResolver(hubConfig),
    credentials: SystemCredentialStore(
      hubConfig,
      onWarning: stderr.writeln,
      preferSystem: Platform.environment['OPENTOOL_CREDENTIAL_STORE'] != 'file',
    ),
  );
  final registry =
      CommandRegistry(
          additionalHelpSections: [
            ManageCommand.helpSection,
            ShortcutExpander.helpSection,
          ],
          helpFooter: const [
            'Run "opentool server --help" or "opentool tool --help" for subcommands.',
          ],
        )
        ..register(LoginCommand(hubContext))
        ..register(LogoutCommand(hubContext))
        ..register(WhoamiCommand(hubContext))
        ..register(SearchCommand(hubContext))
        ..register(PushCommand(hubContext))
        ..register(
          ServerCommand(daemonClient, registries: hubContext.registries),
        )
        ..register(ToolCommand(daemonClient));

  await registry.run(effectiveArgs);
}
