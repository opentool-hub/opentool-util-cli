import 'package:test/test.dart';

import 'package:opentool_cli/src/manage_command.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';

void main() {
  group('ManageCommand.supports', () {
    final manageCommand = ManageCommand(_FakeDaemonClient());

    test('accepts daemon-only system command names and flags', () {
      expect(manageCommand.supports('apikey'), isTrue);
      expect(manageCommand.supports('--version'), isTrue);
      expect(manageCommand.supports('-v'), isTrue);
    });

    test('rejects regular subcommands so registry can handle them', () {
      expect(manageCommand.supports('server'), isFalse);
      expect(manageCommand.supports('tool'), isFalse);
      expect(manageCommand.supports('login'), isFalse);
      expect(manageCommand.supports('logout'), isFalse);
      expect(manageCommand.supports('whoami'), isFalse);
    });
  });
}

class _FakeDaemonClient implements DaemonClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
