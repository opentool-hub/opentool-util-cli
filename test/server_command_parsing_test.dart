import 'dart:io';

import 'package:args/args.dart';
import 'package:dio/dio.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:test/test.dart';

import 'package:opentool_cli/opentool_cli.dart';

void main() {
  group('ServerCommand', () {
    setUp(() => exitCode = 0);
    tearDown(() => exitCode = 0);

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

    test('rejects the removed mutable tag command', () async {
      final serverCommand = ServerCommand(_PullDaemonClient());
      final parser = ArgParser();
      serverCommand.configure(parser);

      await serverCommand.run(parser.parse(['tag', 'server-123', '1.0.0']));

      expect(exitCode, 2);
    });

    test('pull sends an exact Hub reference and resolved registry', () async {
      final temp = Directory.systemTemp.createTempSync('opentool-cli-pull-');
      try {
        final client = _PullDaemonClient();
        final command = ServerCommand(
          client,
          registries: RegistryResolver(
            HubConfigStore(temp),
            environment: const {
              'OPENTOOL_REGISTRY': 'https://environment.example',
            },
          ),
        );
        final parser = ArgParser();
        command.configure(parser);

        await command.run(
          parser.parse([
            ServerCommandName.pull,
            'litevar/demo:1.2.3',
            '--registry',
            'http://localhost:8080',
          ]),
        );

        expect(client.lastPull?.registry, 'http://localhost:8080');
        expect(client.lastPull?.namespace, 'litevar');
        expect(client.lastPull?.name, 'demo');
        expect(client.lastPull?.version, '1.2.3');
        expect(client.lastPull?.client, 'cli');
        expect(exitCode, 0);
      } finally {
        temp.deleteSync(recursive: true);
      }
    });

    test('pull maps a daemon Pull error to a failing exit code', () async {
      final temp = Directory.systemTemp.createTempSync('opentool-cli-pull-');
      try {
        final client = _PullDaemonClient(failPull: true);
        final command = ServerCommand(
          client,
          registries: RegistryResolver(HubConfigStore(temp)),
        );
        final parser = ArgParser();
        command.configure(parser);

        await command.run(
          parser.parse([ServerCommandName.pull, 'litevar/demo:1.2.3']),
        );

        expect(exitCode, 1);
      } finally {
        temp.deleteSync(recursive: true);
      }
    });

    test(
      'pull rejects a non-exact reference before contacting daemon',
      () async {
        final client = _PullDaemonClient();
        final command = ServerCommand(client);
        final parser = ArgParser();
        command.configure(parser);

        await command.run(
          parser.parse([ServerCommandName.pull, 'demo:latest']),
        );

        expect(client.lastPull, isNull);
        expect(exitCode, 2);
      },
    );

    test('export fails when a short Server reference is ambiguous', () async {
      final client = _AmbiguousServerDaemonClient();
      final command = ServerCommand(client);
      final parser = ArgParser();
      command.configure(parser);

      await command.run(parser.parse([ServerCommandName.export, 'demo:1.0.0']));

      expect(exitCode, 1);
      expect(client.exportCalls, 0);
    });

    test('remove maps a stable daemon policy error to exit code 1', () async {
      final client = _PolicyErrorDaemonClient();
      final command = ServerCommand(client);
      final parser = ArgParser();
      command.configure(parser);

      await command.run(parser.parse([ServerCommandName.remove, 'srv-1']));

      expect(exitCode, 1);
    });

    test('remove reports when a shared artifact is retained', () async {
      final client = _DeleteDaemonClient(artifactRemoved: false);
      final command = ServerCommand(client);
      final parser = ArgParser();
      command.configure(parser);
      final capturedOut = _RecordingStdout();

      await IOOverrides.runZoned(
        () => command.run(parser.parse([ServerCommandName.remove, 'srv-1'])),
        stdout: () => capturedOut,
      );

      expect(client.deleteCalls, 1);
      expect(capturedOut.contents, contains('artifact retained'));
      expect(exitCode, 0);
    });
  });
}

class _PullDaemonClient implements DaemonClient {
  final bool failPull;
  PullInfoDto? lastPull;

  _PullDaemonClient({this.failPull = false});

  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'OpenTool Daemon',
    version: '0.5.0',
    apiVersion: 2,
    capabilities: const ['artifactRegistryV2', 'pullSseV1'],
  );

  @override
  Future<void> pullServer(
    PullInfoDto pullInfo, {
    required void Function(PullStartDto pullStart) onStart,
    required void Function(PullDownloadDto pullDownload) onDownload,
    required void Function(PullDoneDto result) onDone,
    required void Function(PullErrorDto error) onPullError,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) async {
    lastPull = pullInfo;
    onStart(
      PullStartDto(
        stage: 'resolving',
        ref: '${pullInfo.namespace}/${pullInfo.name}:${pullInfo.version}',
      ),
    );
    if (failPull) {
      onPullError(
        PullErrorDto(
          code: 'PLATFORM_NOT_SUPPORTED',
          message: 'No artifact is available for this platform',
          retryable: false,
        ),
      );
      return;
    }
    onDownload(PullDownloadDto(stage: 'downloading', percent: 100));
    onDone(
      PullDoneDto(
        server: OpenToolServerDto(
          id: 'srv-1',
          alias: pullInfo.name,
          registry: pullInfo.registry,
          namespace: pullInfo.namespace,
          version: pullInfo.version,
          name: pullInfo.name,
        ),
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _AmbiguousServerDaemonClient implements DaemonClient {
  int exportCalls = 0;

  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'OpenTool Daemon',
    version: '0.5.0',
    apiVersion: 2,
    capabilities: const ['artifactRegistryV2'],
  );

  @override
  Future<List<OpenToolServerDto>> listServer() async => [
    _server('srv-1', 'litevar'),
    _server('srv-2', 'other'),
  ];

  @override
  Future<ServerIdDto> exportServer(String serverId, String targetPath) async {
    exportCalls++;
    return ServerIdDto(id: serverId);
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

class _PolicyErrorDaemonClient implements DaemonClient {
  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'OpenTool Daemon',
    version: '0.5.0',
    apiVersion: 2,
    capabilities: const ['artifactRegistryV2'],
  );

  @override
  Future<ServerDeleteResultDto> deleteServerDetailed(String serverId) async {
    final request = RequestOptions(path: '/servers/$serverId');
    throw DioException(
      requestOptions: request,
      response: Response<dynamic>(
        requestOptions: request,
        statusCode: 409,
        data: const {
          'error': {
            'code': 'SERVER_PROTECTED',
            'message': 'Protected servers can only be changed by their manager',
            'retryable': false,
          },
        },
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DeleteDaemonClient implements DaemonClient {
  final bool artifactRemoved;
  int deleteCalls = 0;

  _DeleteDaemonClient({required this.artifactRemoved});

  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'OpenTool Daemon',
    version: '0.5.0',
    apiVersion: 2,
    capabilities: const ['artifactRegistryV2'],
  );

  @override
  Future<ServerDeleteResultDto> deleteServerDetailed(String serverId) async {
    deleteCalls++;
    return ServerDeleteResultDto(
      id: serverId,
      serverId: serverId,
      artifactRemoved: artifactRemoved,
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
