import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

import 'package:opentool_cli/src/manage_command.dart';
import 'package:opentool_cli/src/util/sudo_helper.dart';
import 'package:opentool_cli/src/version.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';

void main() {
  setUp(() => exitCode = 0);
  tearDown(() => exitCode = 0);

  group('ManageCommand.supports', () {
    final manageCommand = ManageCommand(_FakeDaemonClient());

    test('accepts management command names and flags', () {
      expect(manageCommand.supports('apikey'), isTrue);
      expect(manageCommand.supports('api-key'), isTrue);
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

  test('api-key help is specific to API key management', () async {
    final output = StringBuffer();
    final manageCommand = ManageCommand(_FakeDaemonClient());

    await IOOverrides.runZoned(
      () => manageCommand.runRaw(['api-key', '--help']),
      stdout: () => _FakeStdout(output),
    );

    expect(output.toString(), contains('Usage: opentool api-key <subcommand>'));
    expect(output.toString(), contains('reveal'));
    expect(output.toString(), isNot(contains('Manage Commands:')));
  });

  test('api-key ls hides secrets by default', () async {
    final output = StringBuffer();
    final manageCommand = ManageCommand(
      _ApiKeyDaemonClient(),
      sudoHelper: _FakeSudoHelper(),
    );

    await IOOverrides.runZoned(
      () => manageCommand.runRaw(['api-key', 'ls']),
      stdout: () => _FakeStdout(output),
    );

    expect(output.toString(), contains('fingerprint'));
    expect(output.toString(), isNot(contains('oth_secret_value')));
  });

  test('api-key ls --json emits versioned metadata', () async {
    final output = StringBuffer();
    final manageCommand = ManageCommand(
      _ApiKeyDaemonClient(),
      sudoHelper: _FakeSudoHelper(),
    );

    await IOOverrides.runZoned(
      () => manageCommand.runRaw(['api-key', 'ls', '--json']),
      stdout: () => _FakeStdout(output),
    );

    final result = jsonDecode(output.toString()) as Map<String, dynamic>;
    expect(result['schemaVersion'], 1);
    expect(
      (result['apiKeys'] as List<dynamic>).single,
      isNot(contains('apiKey')),
    );
  });

  test('api-key failures are formatted and set exit code 1', () async {
    final error = StringBuffer();
    final manageCommand = ManageCommand(
      _FailingApiKeyDaemonClient(),
      sudoHelper: _FakeSudoHelper(),
    );

    await IOOverrides.runZoned(
      () => manageCommand.runRaw(['api-key', 'ls']),
      stderr: () => _FakeStdout(error),
    );

    expect(exitCode, 1);
    expect(
      error.toString(),
      contains('HTTP 403 [HOST_AUTH_REQUIRED] sudo token expired'),
    );
  });

  test('api-key reveal explicitly prints one secret', () async {
    final output = StringBuffer();
    final manageCommand = ManageCommand(
      _ApiKeyDaemonClient(),
      sudoHelper: _FakeSudoHelper(),
    );

    await IOOverrides.runZoned(
      () => manageCommand.runRaw(['api-key', 'reveal', 'ci']),
      stdout: () => _FakeStdout(output),
    );

    expect(output.toString().trim(), 'oth_secret_value');
  });

  test('api-key rm resolves a safe reference before deleting', () async {
    final daemonClient = _ApiKeyDaemonClient();
    final manageCommand = ManageCommand(
      daemonClient,
      sudoHelper: _FakeSudoHelper(),
    );

    await manageCommand.runRaw(['api-key', 'rm', 'ci']);

    expect(daemonClient.deletedApiKey, 'oth_secret_value');
    expect(exitCode, 0);
  });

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
          'buildSseTerminalV1',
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
          'buildSseTerminalV1',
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
      'buildSseTerminalV1',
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

  test('global activation exposes the opentool executable', () {
    final pubspec =
        loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;
    final executable = pubspec['executables']['opentool'];
    expect(executable, 'opentool');
    expect(File('bin/$executable.dart').existsSync(), isTrue);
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
        'buildSseTerminalV1',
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

class _ApiKeyDaemonClient implements DaemonClient {
  String? deletedApiKey;

  @override
  Future<List<ApiKeyDto>> listApiKeys({required String sudoToken}) async => [
    ApiKeyDto(
      name: 'ci',
      apiKey: 'oth_secret_value',
      createdAt: DateTime.utc(2026, 1, 1),
    ),
  ];

  @override
  Future<void> deleteApiKey({
    required String sudoToken,
    required String apiKey,
  }) async {
    deletedApiKey = apiKey;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingApiKeyDaemonClient extends _ApiKeyDaemonClient {
  @override
  Future<List<ApiKeyDto>> listApiKeys({required String sudoToken}) async {
    throw const DaemonApiException(
      code: 'HOST_AUTH_REQUIRED',
      message: 'sudo token expired',
      retryable: false,
      statusCode: 403,
    );
  }
}

class _FakeSudoHelper extends SudoHelper {
  @override
  Future<String> issueToken() async => 'sudo-token';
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
