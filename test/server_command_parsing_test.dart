import 'dart:convert';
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

    test('import accepts a positional file', () async {
      final client = _ImportDaemonClient();
      final command = ServerCommand(client);
      final parser = ArgParser();
      command.configure(parser);
      const file = './server.ots';

      await command.run(parser.parse([ServerCommandName.import, file]));

      expect(exitCode, 0);
      expect(client.versionCalls, 1);
      expect(client.importCalls, 1);
    });

    test('import keeps --file as a compatibility option', () async {
      final client = _ImportDaemonClient();
      final command = ServerCommand(client);
      final parser = ArgParser();
      command.configure(parser);

      await command.run(
        parser.parse([ServerCommandName.import, '--file', './server.ots']),
      );

      expect(client.importCalls, 1);
      expect(exitCode, 0);
    });

    test('build validates required options before contacting daemon', () async {
      final client = _ImportDaemonClient();
      final command = ServerCommand(client);
      final parser = ArgParser();
      command.configure(parser);

      await command.run(parser.parse([ServerCommandName.build]));

      expect(exitCode, 2);
      expect(client.versionCalls, 0);
    });

    test(
      'server subcommand help is specific and does not contact daemon',
      () async {
        final client = _ImportDaemonClient();
        final command = ServerCommand(client);
        final parser = ArgParser();
        command.configure(parser);
        final capturedOut = _RecordingStdout();

        await IOOverrides.runZoned(
          () => command.run(parser.parse([ServerCommandName.build, '--help'])),
          stdout: () => capturedOut,
        );

        expect(capturedOut.contents, contains('Usage: opentool server build'));
        expect(capturedOut.contents, isNot(contains('server pull')));
        expect(client.versionCalls, 0);
      },
    );

    test('server ls --json emits valid JSON', () async {
      final command = ServerCommand(_ListDaemonClient());
      final parser = ArgParser();
      command.configure(parser);
      final capturedOut = _RecordingStdout();

      await IOOverrides.runZoned(
        () => command.run(parser.parse([ServerCommandName.list, '--json'])),
        stdout: () => capturedOut,
      );

      final result = jsonDecode(capturedOut.contents) as Map<String, dynamic>;
      expect(result['schemaVersion'], 1);
      expect(
        (result['servers'] as List<dynamic>).single,
        containsPair('id', 'srv-1'),
      );
    });

    test('build keeps --opentoolfile as an option alias', () {
      final command = ServerCommand(_ImportDaemonClient());
      final parser = ArgParser();
      command.configure(parser);

      final results = parser.parse([
        ServerCommandName.build,
        '--opentoolfile',
        './Opentoolfile',
        '--name',
        'demo',
      ]).command!;

      expect(results['file'], './Opentoolfile');
    });

    test('build prints daemon command diagnostics to stderr', () async {
      final client = _BuildFailureDaemonClient();
      final command = ServerCommand(
        client,
        buildServerOperation: client.buildServer,
      );
      final parser = ArgParser();
      command.configure(parser);
      final capturedErr = _RecordingStdout();

      await IOOverrides.runZoned(
        () => command.run(
          parser.parse([
            ServerCommandName.build,
            '--file',
            './Opentoolfile',
            '--name',
            'mock-tool',
            '--tag',
            '1.0.0',
          ]),
        ),
        stderr: () => capturedErr,
      );

      expect(exitCode, 1);
      expect(
        capturedErr.contents,
        contains(
          'Build failed: HTTP 422 [BUILD_COMMAND_FAILED] Build command failed',
        ),
      );
      expect(
        capturedErr.contents,
        contains('Command: dart compile exe bin/main.dart'),
      );
      expect(capturedErr.contents, contains('Exit code: 254'));
      expect(capturedErr.contents, contains('stderr:\nAOT compilation failed'));
    });

    test('build consumes a terminal SSE error from the daemon', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final serving = server.listen((request) async {
        if (request.uri.path == '/opentool-daemon/version') {
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'name': 'OpenTool Daemon',
              'version': '0.5.1',
              'apiVersion': 2,
              'capabilities': ['artifactRegistryV2', 'buildSseTerminalV1'],
            }),
          );
        } else if (request.uri.path == '/opentool-daemon/servers/build') {
          request.response.headers.contentType = ContentType(
            'text',
            'event-stream',
          );
          request.response.write(
            'event:error\n'
            'data:${jsonEncode({
              'status': 422,
              'code': 'BUILD_COMMAND_FAILED',
              'message': 'Build command failed',
              'retryable': false,
              'details': {'command': 'mv build/tool /tmp/tool', 'exitCode': 1, 'stderr': "'mv' is not recognized"},
            })}\n\n',
          );
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });

      try {
        final command = ServerCommand(
          DaemonClient(host: server.address.host, port: server.port),
        );
        final parser = ArgParser();
        command.configure(parser);
        final capturedErr = _RecordingStdout();

        await IOOverrides.runZoned(
          () => command.run(
            parser.parse([
              ServerCommandName.build,
              '--file',
              './Opentoolfile',
              '--name',
              'mock-tool',
              '--tag',
              '1.0.0',
            ]),
          ),
          stderr: () => capturedErr,
        );

        expect(exitCode, 1);
        expect(capturedErr.contents, contains('HTTP 422'));
        expect(capturedErr.contents, contains('[BUILD_COMMAND_FAILED]'));
        expect(
          capturedErr.contents,
          contains('Command: mv build/tool /tmp/tool'),
        );
        expect(capturedErr.contents, contains('Exit code: 1'));
        expect(
          capturedErr.contents,
          contains("stderr:\n'mv' is not recognized"),
        );
      } finally {
        await server.close(force: true);
        await serving.cancel();
      }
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

class _BuildFailureDaemonClient implements DaemonClient {
  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'OpenTool Daemon',
    version: '0.5.1',
    apiVersion: 2,
    capabilities: const ['artifactRegistryV2', 'buildSseTerminalV1'],
  );

  @override
  Future<void> buildServer(
    BuildInfoDto buildInfoDto, {
    required void Function(EventMessageDto startMessage) onStart,
    required void Function(CommandOutputDto commandOutput) onData,
    required void Function(EventMessageDto doneMessage) onDone,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) async {
    onError?.call(
      const DaemonApiException(
        code: 'BUILD_COMMAND_FAILED',
        message: 'Build command failed',
        retryable: false,
        statusCode: 422,
        details: {
          'command': 'dart compile exe bin/main.dart',
          'exitCode': 254,
          'stderr': 'AOT compilation failed',
        },
      ),
      StackTrace.current,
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

class _ImportDaemonClient implements DaemonClient {
  int versionCalls = 0;
  int importCalls = 0;

  @override
  Future<VersionDto> getVersion() async {
    versionCalls++;
    return VersionDto(
      name: 'OpenTool Daemon',
      version: '0.5.0',
      apiVersion: 2,
      capabilities: const ['artifactRegistryV2'],
    );
  }

  @override
  Future<OpenToolServerDto> importServer(String sourcePath) async {
    importCalls++;
    return _server('srv-1', 'local');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ListDaemonClient implements DaemonClient {
  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'OpenTool Daemon',
    version: '0.5.0',
    apiVersion: 2,
    capabilities: const ['artifactRegistryV2'],
  );

  @override
  Future<List<OpenToolServerDto>> listServer() async => [
    _server('srv-1', 'local'),
  ];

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
