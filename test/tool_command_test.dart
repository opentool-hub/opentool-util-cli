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
}

class _FakeDaemonClient implements DaemonClient {
  int listToolCalls = 0;
  int listServerCalls = 0;

  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'OpenTool Daemon',
    version: '0.4.0',
    apiVersion: 2,
    capabilities: const ['artifactRegistryV2', 'toolMaterializationV1'],
  );

  @override
  Future<List<ToolDto>> listTool(String? all) async {
    listToolCalls++;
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
    version: '0.4.0',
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

OpenToolServerDto _server(String id, String namespace) => OpenToolServerDto(
  id: id,
  alias: 'demo',
  registry: 'local',
  namespace: namespace,
  name: 'demo',
  version: '1.0.0',
);
