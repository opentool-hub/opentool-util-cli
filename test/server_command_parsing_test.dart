import 'package:args/args.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:test/test.dart';

import 'package:opentool_cli/opentool_cli.dart';

void main() {
  group('ServerCommand', () {
    test('parses rm with positional server id', () {
      final serverCommand = ServerCommand(
        DaemonClient(host: '127.0.0.1', port: 0),
      );
      final top = ArgParser();
      final serverParser = ArgParser();
      serverCommand.configure(serverParser);
      top.addCommand(CommandName.server, serverParser);

      final results = top.parse([CommandName.server, 'rm', 'server-123']);

      expect(results.command?.command?.name, 'rm');
      expect(results.command?.command?.rest, ['server-123']);
    });

    test('parses tag with positional server id and tag', () {
      final serverCommand = ServerCommand(
        DaemonClient(host: '127.0.0.1', port: 0),
      );
      final top = ArgParser();
      final serverParser = ArgParser();
      serverCommand.configure(serverParser);
      top.addCommand(CommandName.server, serverParser);

      final results = top.parse([
        CommandName.server,
        'tag',
        'server-123',
        '1.0.0',
      ]);

      expect(results.command?.command?.name, 'tag');
      expect(results.command?.command?.rest, ['server-123', '1.0.0']);
    });
  });
}
