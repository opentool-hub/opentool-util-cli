import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'package:opentool_cli/src/manage_command.dart';
import 'package:opentool_cli/src/version.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';

void main() {
  setUp(() => exitCode = 0);
  tearDown(() => exitCode = 0);

  group('ManageCommand.supports', () {
    final manageCommand = ManageCommand(_FakeDaemonClient());

    test('accepts management command names and flags', () {
      expect(manageCommand.supports('apikey'), isTrue);
      expect(manageCommand.supports('--version'), isTrue);
      expect(manageCommand.supports('-v'), isTrue);
      expect(manageCommand.supports('version'), isTrue);
    });

    test('rejects regular subcommands so registry can handle them', () {
      expect(manageCommand.supports('server'), isFalse);
      expect(manageCommand.supports('tool'), isFalse);
      expect(manageCommand.supports('login'), isFalse);
      expect(manageCommand.supports('logout'), isFalse);
      expect(manageCommand.supports('whoami'), isFalse);
    });
  });

  test(
    '--version writes only the local CLI version without querying daemon',
    () async {
      final output = StringBuffer();
      final daemonClient = _FakeDaemonClient();
      final manageCommand = ManageCommand(daemonClient, cliVersion: '1.2.3');

      await IOOverrides.runZoned(
        () => manageCommand.runRaw(['--version']),
        stdout: () => _FakeStdout(output),
      );

      expect(jsonDecode(output.toString()), {
        'name': 'opentool-cli',
        'version': '1.2.3',
      });
      expect(daemonClient.getVersionCalls, 0);
    },
  );

  test('version writes CLI, daemon, and compatibility as valid JSON', () async {
    final output = StringBuffer();
    final manageCommand = ManageCommand(
      _FakeDaemonClient(),
      cliVersion: '1.2.3',
    );

    await IOOverrides.runZoned(
      () => manageCommand.runRaw(['version']),
      stdout: () => _FakeStdout(output),
    );

    expect(jsonDecode(output.toString()), {
      'client': {'name': 'opentool-cli', 'version': '1.2.3'},
      'daemon': {
        'name': 'opentool-daemon',
        'version': '0.5.0',
        'apiVersion': 2,
        'capabilities': [
          'artifactRegistryV2',
          'pullSseV1',
          'startToolTerminalV1',
          'toolMaterializationV1',
        ],
      },
      'compatibility': {
        'daemonReachable': true,
        'compatible': true,
        'minimumApiVersion': 2,
        'requiredCapabilities': [
          'artifactRegistryV2',
          'pullSseV1',
          'startToolTerminalV1',
          'toolMaterializationV1',
        ],
        'missingCapabilities': <dynamic>[],
      },
    });
    expect(exitCode, 0);
  });

  test('version reports an unreachable daemon and exits non-zero', () async {
    final output = StringBuffer();
    final manageCommand = ManageCommand(
      _FailingDaemonClient(),
      cliVersion: '1.2.3',
    );

    await IOOverrides.runZoned(
      () => manageCommand.runRaw(['version']),
      stdout: () => _FakeStdout(output),
    );

    final result = jsonDecode(output.toString()) as Map<String, dynamic>;
    expect(result['client'], {'name': 'opentool-cli', 'version': '1.2.3'});
    expect(result['daemon'], isNull);
    expect(result['compatibility'], containsPair('daemonReachable', false));
    expect(result['compatibility'], containsPair('compatible', false));
    expect(
      result['compatibility'],
      containsPair('error', contains('connection refused')),
    );
    expect(exitCode, 1);
  });

  test('version reports daemon incompatibility and exits non-zero', () async {
    final output = StringBuffer();
    final manageCommand = ManageCommand(
      _IncompatibleDaemonClient(),
      cliVersion: '1.2.3',
    );

    await IOOverrides.runZoned(
      () => manageCommand.runRaw(['version']),
      stdout: () => _FakeStdout(output),
    );

    final result = jsonDecode(output.toString()) as Map<String, dynamic>;
    final compatibility = result['compatibility'] as Map<String, dynamic>;
    expect(compatibility['daemonReachable'], isTrue);
    expect(compatibility['compatible'], isFalse);
    expect(compatibility['missingCapabilities'], [
      'pullSseV1',
      'startToolTerminalV1',
      'toolMaterializationV1',
    ]);
    expect(exitCode, 1);
  });

  test('embedded CLI version matches pubspec.yaml', () {
    final pubspec =
        loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;
    expect(opentoolCliVersion, pubspec['version']);
  });
}

class _FakeDaemonClient implements DaemonClient {
  int getVersionCalls = 0;

  @override
  Future<VersionDto> getVersion() async {
    getVersionCalls += 1;
    return VersionDto(
      name: 'opentool-daemon',
      version: '0.5.0',
      apiVersion: 2,
      capabilities: const [
        'artifactRegistryV2',
        'pullSseV1',
        'startToolTerminalV1',
        'toolMaterializationV1',
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingDaemonClient implements DaemonClient {
  @override
  Future<VersionDto> getVersion() =>
      Future<VersionDto>.error(Exception('connection refused'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _IncompatibleDaemonClient implements DaemonClient {
  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'opentool-daemon',
    version: '0.3.0',
    apiVersion: 1,
    capabilities: const ['artifactRegistryV2'],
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
