import 'package:args/args.dart';

import '../command.dart';
import '../hub/hub_error.dart';
import 'hub_command_support.dart';

class LogoutCommand implements Command {
  final HubCommandContext context;

  LogoutCommand(this.context);

  @override
  String get name => 'logout';

  @override
  String get description => 'Revoke the current Hub CLI token';

  @override
  void configure(ArgParser parser) {
    parser
      ..addOption('registry', help: 'Hub registry origin')
      ..addFlag('json', negatable: false, help: 'Output stable JSON')
      ..addFlag('help', abbr: 'h', negatable: false);
  }

  @override
  Future<void> run(ArgResults results) async {
    final jsonMode = results['json'] as bool;
    if (results['help'] == true) {
      context.out.writeln(
        'Usage: opentool logout [REGISTRY] [--registry URL] [--json]',
      );
      return;
    }
    await context.guard(jsonMode, () async {
      if (results.rest.length > 1) {
        throw const HubException(
          'INVALID_INPUT',
          'logout accepts at most one REGISTRY argument',
        );
      }
      final registry = context.registries.resolve(
        positional: results.rest.isEmpty ? null : results.rest.first,
        option: results['registry'] as String?,
      );
      final credential = await context.credentials.read(registry);
      if (credential != null) {
        final client = context.createClient(
          registry,
          token: credential.accessToken,
        );
        await client.logout();
        await context.credentials.delete(registry);
      }
      if (jsonMode) {
        context.jsonResult({'registry': registry, 'loggedOut': true});
      } else {
        context.out.writeln('Logged out from $registry.');
      }
    });
  }
}
