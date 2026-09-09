import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:opentool_cli/src/tool_command.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:test/test.dart';

void main() {
  setUp(() => exitCode = 0);
  tearDown(() => exitCode = 0);

  test('tool ls uses server metadata from the tool response', () async {
    final client = _FakeDaemonClient();
    final command = ToolCommand(client);
    final parser = ArgParser();
    command.configure(parser);

    await command.run(parser.parse([ToolCommandName.list]));

    expect(client.listToolCalls, 1);
    expect(client.listServerCalls, 0);
  });

  for (final allFlag in ['-a', '--all']) {
    test('tool ls $allFlag requests all tools from the daemon', () async {
      final client = _FakeDaemonClient();
      final command = ToolCommand(client);
      final parser = ArgParser();
      command.configure(parser);

      await command.run(parser.parse([ToolCommandName.list, allFlag]));

      expect(client.lastListAll, '1');
    });
  }

  test('tool ls parses --with-api-keys as a boolean flag', () {
    final command = ToolCommand(_FakeDaemonClient());
    final parser = ArgParser();
    command.configure(parser);

    final results = parser.parse([
      ToolCommandName.list,
      '--with-api-keys',
    ]).command!;

    expect(results['with-api-keys'], isTrue);
  });

  test('tool ls --json emits valid JSON', () async {
    final client = _FakeDaemonClient();
    final command = ToolCommand(client);
    final parser = ArgParser();
    command.configure(parser);
    final capturedOut = _RecordingStdout();

    await IOOverrides.runZoned(
      () => command.run(parser.parse([ToolCommandName.list, '--json'])),
      stdout: () => capturedOut,
    );

    final result = jsonDecode(capturedOut.contents) as Map<String, dynamic>;
    expect(result['schemaVersion'], 1);
    expect(
      (result['tools'] as List<dynamic>).single,
      containsPair('id', 'tool-1'),
    );
  });

  test('tool ls formats structured daemon failures', () async {
    final command = ToolCommand(_ListFailureDaemonClient());
    final parser = ArgParser();
    command.configure(parser);
    final capturedErr = _RecordingStdout();

    await IOOverrides.runZoned(
      () => command.run(parser.parse([ToolCommandName.list])),
      stderr: () => capturedErr,
    );

    expect(exitCode, 1);
    expect(
      capturedErr.contents,
      contains('List Tools failed: HTTP 404 [TOOL_NOT_FOUND]'),
    );
  });

  test(
    'tool subcommand help is specific and does not contact daemon',
    () async {
      final client = _FakeDaemonClient();
      final command = ToolCommand(client);
      final parser = ArgParser();
      command.configure(parser);
      final capturedOut = _RecordingStdout();

      await IOOverrides.runZoned(
        () => command.run(parser.parse([ToolCommandName.list, '--help'])),
        stdout: () => capturedOut,
      );

      expect(capturedOut.contents, contains('Usage: opentool tool ls'));
      expect(capturedOut.contents, isNot(contains('stream-call')));
      expect(client.versionCalls, 0);
    },
  );

  test('tool call validates its function before contacting daemon', () async {
    final client = _FakeDaemonClient();
    final command = ToolCommand(client);
    final parser = ArgParser();
    command.configure(parser);

    await command.run(parser.parse([ToolCommandName.call, 'tool-1']));

    expect(exitCode, 2);
    expect(client.versionCalls, 0);
  });

  for (final aliasArgs in [
    [ToolCommandName.alias, 'tool-1', 'calculator'],
    [ToolCommandName.alias, 'tool-1', '--alias', 'calculator'],
  ]) {
    test('tool alias accepts ${aliasArgs.skip(2).join(' ')}', () async {
      final client = _FakeDaemonClient();
      final command = ToolCommand(client);
      final parser = ArgParser();
      command.configure(parser);

      await command.run(parser.parse(aliasArgs));

      expect(client.lastAlias, 'calculator');
      expect(exitCode, 0);
    });
  }

  test('legacy camelCase tool command and options remain parseable', () {
    final command = ToolCommand(_FakeDaemonClient());
    final parser = ArgParser();
    command.configure(parser);

    final stream = parser.parse([
      ToolCommandName.legacyStreamCall,
      'tool-1',
      '--function',
      'add',
      '--callId',
      'call-1',
    ]).command!;
    final run = parser.parse([
      ToolCommandName.run,
      'srv-1',
      '--hostType',
      '127.0.0.1',
    ]).command!;
    final inspect = parser.parse([
      ToolCommandName.legacyLoad,
      'tool-1',
    ]).command!;

    expect(stream.name, ToolCommandName.legacyStreamCall);
    expect(stream['call-id'], 'call-1');
    expect(run['host'], '127.0.0.1');
    expect(inspect.name, ToolCommandName.legacyLoad);
  });

  test('formats canonical Tool Server metadata', () {
    expect(
      formatToolServerLabel(
        ToolServerDto(
          namespace: 'hub/opentool',
          name: 'demo',
          version: '1.0.0',
        ),
        'running',
      ),
      'hub/opentool/demo:1.0.0',
    );
  });

  test('tool run fails when a short Server reference is ambiguous', () async {
    final client = _RunDaemonClient(
      servers: [_server('srv-1', 'litevar'), _server('srv-2', 'other')],
    );
    final command = ToolCommand(client);
    final parser = ArgParser();
    command.configure(parser);

    await command.run(parser.parse([ToolCommandName.run, 'demo:1.0.0']));

    expect(exitCode, 1);
    expect(client.runCalls, 0);
  });

  test('tool run fails when daemon returns a command error', () async {
    final client = _RunDaemonClient(
      servers: [_server('srv-1', 'litevar')],
      resultError: 'Tool failed to start',
    );
    final command = ToolCommand(client);
    final parser = ArgParser();
    command.configure(parser);

    await command.run(parser.parse([ToolCommandName.run, 'srv-1']));

    expect(exitCode, 1);
  });

  test('tool run fails when the daemon request throws', () async {
    final client = _RunDaemonClient(
      servers: [_server('srv-1', 'litevar')],
      throwOnRun: true,
    );
    final command = ToolCommand(client);
    final parser = ArgParser();
    command.configure(parser);

    await command.run(parser.parse([ToolCommandName.run, 'srv-1']));

    expect(exitCode, 1);
  });

  test('tool start forwards output and waits for terminal success', () async {
    final client = _StartDaemonClient();
    final command = ToolCommand(client);
    final parser = ArgParser();
    command.configure(parser);
    final capturedOut = _RecordingStdout();
    final capturedErr = _RecordingStdout();

    await IOOverrides.runZoned(
      () => command.run(parser.parse([ToolCommandName.start, 'tool-1'])),
      stdout: () => capturedOut,
      stderr: () => capturedErr,
    );

    expect(client.startCalls, 1);
    expect(client.timeoutSeconds, -1);
    expect(capturedOut.contents, contains('  starting tool  '));
    expect(capturedErr.contents, contains('  startup warning  '));
    expect(exitCode, 0);
  });

  test('tool start returns a failing exit code on terminal error', () async {
    final client = _StartDaemonClient(fail: true);
    final command = ToolCommand(client);
    final parser = ArgParser();
    command.configure(parser);
    final capturedOut = _RecordingStdout();
    final capturedErr = _RecordingStdout();

    await IOOverrides.runZoned(
      () => command.run(parser.parse([ToolCommandName.start, 'tool-1'])),
      stdout: () => capturedOut,
      stderr: () => capturedErr,
    );

    expect(exitCode, 1);
    expect(capturedErr.contents, contains('[TOOL_START_FAILED] boom'));
  });

  test('tool start requires the terminal capability', () async {
    final client = _StartDaemonClient(includeTerminalCapability: false);
    final command = ToolCommand(client);
    final parser = ArgParser();
    command.configure(parser);

    await command.run(parser.parse([ToolCommandName.start, 'tool-1']));

    expect(exitCode, 1);
    expect(client.startCalls, 0);
  });
}

class _FakeDaemonClient implements DaemonClient {
  int listToolCalls = 0;
  int listServerCalls = 0;
  int versionCalls = 0;
  String? lastListAll;
  String? lastAlias;

  @override
  Future<VersionDto> getVersion() async {
    versionCalls++;
    return VersionDto(
      name: 'OpenTool Daemon',
      version: '0.5.0',
      apiVersion: 2,
      capabilities: const ['artifactRegistryV2', 'toolMaterializationV1'],
    );
  }

  @override
  Future<List<ToolDto>> listTool(String? all) async {
    listToolCalls++;
    lastListAll = all;
    return [
      ToolDto(
        id: 'tool-1',
        alias: 'alpha',
        host: '127.0.0.1',
        port: 9000,
        status: 'running',
        serverId: 'server-1',
        server: ToolServerDto(
          namespace: 'hub/opentool',
          name: 'demo',
          version: '1.0.0',
        ),
      ),
    ];
  }

  @override
  Future<List<OpenToolServerDto>> listServer() async {
    listServerCalls++;
    return const [];
  }

  @override
  Future<ToolDto> setAliasTool(String toolId, String alias) async {
    lastAlias = alias;
    return ToolDto(
      id: toolId,
      alias: alias,
      host: '127.0.0.1',
      port: 9000,
      status: 'running',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RunDaemonClient implements DaemonClient {
  final List<OpenToolServerDto> servers;
  final String? resultError;
  final bool throwOnRun;
  int runCalls = 0;

  _RunDaemonClient({
    required this.servers,
    this.resultError,
    this.throwOnRun = false,
  });

  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'OpenTool Daemon',
    version: '0.5.0',
    apiVersion: 2,
    capabilities: const ['artifactRegistryV2', 'toolMaterializationV1'],
  );

  @override
  Future<List<OpenToolServerDto>> listServer() async => servers;

  @override
  Future<CommandResultDto> runServer(
    String serverId,
    String? hostType, {
    int timeoutSeconds = -1,
    List<String>? extraCmds,
  }) async {
    runCalls++;
    if (throwOnRun) throw StateError('daemon request failed');
    return CommandResultDto(command: 'run', error: resultError);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ListFailureDaemonClient implements DaemonClient {
  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'OpenTool Daemon',
    version: '0.5.1',
    apiVersion: 2,
    capabilities: const ['artifactRegistryV2', 'toolMaterializationV1'],
  );

  @override
  Future<List<ToolDto>> listTool(String? all) async {
    throw const DaemonApiException(
      code: 'TOOL_NOT_FOUND',
      message: 'Tool was not found',
      retryable: false,
      statusCode: 404,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StartDaemonClient implements DaemonClient {
  final bool fail;
  final bool includeTerminalCapability;
  int startCalls = 0;
  int? timeoutSeconds;

  _StartDaemonClient({
    this.fail = false,
    this.includeTerminalCapability = true,
  });

  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'OpenTool Daemon',
    version: '0.5.0',
    apiVersion: 2,
    capabilities: [
      'artifactRegistryV2',
      'toolMaterializationV1',
      if (includeTerminalCapability) 'startToolTerminalV1',
    ],
  );

  @override
  Future<void> startTool(
    String toolId, {
    required void Function(CommandResultDto commandOutput) onData,
    required void Function(CommandResultDto commandError) onError,
    void Function(Object error, StackTrace stackTrace)? onStreamError,
    int timeoutSeconds = -1,
  }) async {
    startCalls++;
    this.timeoutSeconds = timeoutSeconds;
    onData(CommandResultDto(command: 'startTool', output: '  starting tool  '));
    onData(
      CommandResultDto(command: 'startTool', error: '  startup warning  '),
    );
    if (!fail) return;

    final result = CommandResultDto(command: 'startTool', error: 'boom');
    onError(result);
    throw DaemonApiException(
      code: 'TOOL_START_FAILED',
      message: result.error!,
      retryable: false,
      details: result.toJson(),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingStdout implements Stdout {
  final StringBuffer _buffer = StringBuffer();

  String get contents => _buffer.toString();

  @override
  void write(Object? object) => _buffer.write(object);

  @override
  void writeln([Object? object = '']) => _buffer.writeln(object);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

OpenToolServerDto _server(String id, String namespace) => OpenToolServerDto(
  id: id,
  alias: 'demo',
  registry: 'local',
  namespace: namespace,
  name: 'demo',
  version: '1.0.0',
);
