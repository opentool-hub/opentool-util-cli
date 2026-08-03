import 'dart:io';

import 'package:args/args.dart';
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

    test('parses tag with positional server id and tag', () {
      final serverCommand = ServerCommand(
        DaemonClient(host: '127.0.0.1', port: 0),
      );
      final top = ArgParser();
      final serverParser = ArgParser();
      serverCommand.configure(serverParser);
      top.addCommand(CommandName.server, serverParser);

      final results = top.parse([
        CommandName.server,
        'tag',
        'server-123',
        '1.0.0',
      ]);

      expect(results.command?.command?.name, 'tag');
      expect(results.command?.command?.rest, ['server-123', '1.0.0']);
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

    test('pull maps a daemon install error to a failing exit code', () async {
      final temp = Directory.systemTemp.createTempSync('opentool-cli-pull-');
      try {
        final client = _PullDaemonClient(failInstall: true);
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
  });
}

class _PullDaemonClient implements DaemonClient {
  final bool failInstall;
  PullInfoDto? lastPull;

  _PullDaemonClient({this.failInstall = false});

  @override
  Future<void> pullServer(
    PullInfoDto pullInfo, {
    required void Function(PullStartDto pullStart) onStart,
    required void Function(PullDownloadDto pullDownload) onDownload,
    required void Function(PullDoneDto result) onDone,
    required void Function(PullErrorDto error) onInstallError,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) async {
    lastPull = pullInfo;
    onStart(
      PullStartDto(
        stage: 'resolving',
        ref: '${pullInfo.namespace}/${pullInfo.name}:${pullInfo.version}',
      ),
    );
    if (failInstall) {
      onInstallError(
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
          repo: pullInfo.namespace,
          name: pullInfo.name,
          tag: pullInfo.version,
        ),
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
