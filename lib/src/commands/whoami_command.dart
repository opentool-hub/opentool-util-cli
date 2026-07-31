import 'package:args/args.dart';

import '../command.dart';
import '../hub/hub_error.dart';
import 'hub_command_support.dart';

class WhoamiCommand implements Command {
  final HubCommandContext context;

  WhoamiCommand(this.context);

  @override
  String get name => 'whoami';

  @override
  String get description => 'Show the current Hub user and memberships';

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
        'Usage: opentool whoami [REGISTRY] [--registry URL] [--json]',
      );
      return;
    }
    await context.guard(jsonMode, () async {
      if (results.rest.length > 1) {
        throw const HubException(
          'INVALID_INPUT',
          'whoami accepts at most one REGISTRY argument',
        );
      }
      final registry = context.registries.resolve(
        positional: results.rest.isEmpty ? null : results.rest.first,
        option: results['registry'] as String?,
      );
      final credential = await context.requireCredential(registry);
      final workspace = await context
          .createClient(registry, token: credential.accessToken)
          .publisher();
      if (jsonMode) {
        context.jsonResult({
          'registry': registry,
          'user': workspace.user.toJson(),
          'memberships': workspace.memberships
              .map((item) => item.toJson())
              .toList(),
        });
      } else {
        context.out.writeln('Registry: $registry');
        context.out.writeln(
          'User: ${workspace.user.displayName} (${workspace.user.subject})',
        );
        if (workspace.user.email != null) {
          context.out.writeln('Email: ${workspace.user.email}');
        }
        context.out.writeln('MEMBERSHIP  ROLE       STATUS');
        for (final item in workspace.memberships) {
          context.out.writeln(
            '${item.slug.padRight(11)} '
            '${item.role.padRight(10)} ${item.status}',
          );
        }
      }
    });
  }
}
