import 'dart:io';

import 'package:args/args.dart';
import 'package:opentool_cli/opentool_cli.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:test/test.dart';

void main() {
  setUp(() => exitCode = 0);
  tearDown(() => exitCode = 0);

  test(
    'Server commands reject an incompatible daemon before the request',
    () async {
      final client = _IncompatibleDaemonClient();
      final command = ServerCommand(client);
      final parser = ArgParser();
      command.configure(parser);

      await command.run(parser.parse([ServerCommandName.list]));

      expect(exitCode, 1);
      expect(client.listServerCalls, 0);
    },
  );

  test(
    'Tool commands reject an incompatible daemon before the request',
    () async {
      final client = _IncompatibleDaemonClient();
      final command = ToolCommand(client);
      final parser = ArgParser();
      command.configure(parser);

      await command.run(parser.parse([ToolCommandName.list]));

      expect(exitCode, 1);
      expect(client.listToolCalls, 0);
    },
  );
}

class _IncompatibleDaemonClient implements DaemonClient {
  int listServerCalls = 0;
  int listToolCalls = 0;

  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'OpenTool Daemon',
    version: '0.3.0',
    apiVersion: 1,
    capabilities: const [],
  );

  @override
  Future<List<OpenToolServerDto>> listServer() async {
    listServerCalls++;
    return const [];
  }

  @override
  Future<List<ToolDto>> listTool(String? all) async {
    listToolCalls++;
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
