import 'dart:convert';
import 'dart:io';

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

  test('--version writes the daemon version as valid JSON', () async {
    final output = StringBuffer();
    final manageCommand = ManageCommand(_FakeDaemonClient());

    await IOOverrides.runZoned(
      () => manageCommand.runRaw(['--version']),
      stdout: () => _FakeStdout(output),
    );

    expect(jsonDecode(output.toString()), {
      'name': 'opentool-daemon',
      'version': '0.4.0',
      'apiVersion': 2,
      'capabilities': ['artifact_registry'],
    });
  });
}

class _FakeDaemonClient implements DaemonClient {
  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'opentool-daemon',
    version: '0.4.0',
    apiVersion: 2,
    capabilities: const ['artifact_registry'],
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStdout implements Stdout {
  _FakeStdout(this.output);

  final StringBuffer output;

  @override
  void writeln([Object? object = '']) => output.writeln(object);

  @override
  bool get supportsAnsiEscapes => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
