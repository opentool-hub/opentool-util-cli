import 'package:args/args.dart';
import 'package:opentool_cli/src/tool_command.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:test/test.dart';

void main() {
  test('tool ls uses server metadata from the tool response', () async {
    final client = _FakeDaemonClient();
    final command = ToolCommand(client);
    final parser = ArgParser();
    command.configure(parser);

    await command.run(parser.parse([ToolCommandName.list]));

    expect(client.listToolCalls, 1);
    expect(client.listServerCalls, 0);
  });
}

class _FakeDaemonClient implements DaemonClient {
  int listToolCalls = 0;
  int listServerCalls = 0;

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
        server: ToolServerDto(repo: 'hub/opentool', name: 'demo', tag: '1.0.0'),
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
