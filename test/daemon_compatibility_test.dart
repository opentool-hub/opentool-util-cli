import 'package:opentool_cli/src/daemon_compatibility.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:test/test.dart';

void main() {
  group('DaemonCompatibility', () {
    test('rejects daemon API versions below 2', () async {
      final compatibility = DaemonCompatibility(
        _VersionDaemonClient(apiVersion: 1),
      );

      await expectLater(
        compatibility.require(),
        throwsA(
          isA<DaemonCompatibilityException>()
              .having((error) => error.apiVersion, 'apiVersion', 1)
              .having(
                (error) => error.toString(),
                'message',
                contains('requires daemon API version 2 or newer'),
              ),
        ),
      );
    });

    test('rejects a daemon missing a required capability', () async {
      final compatibility = DaemonCompatibility(
        _VersionDaemonClient(
          apiVersion: 2,
          capabilities: const ['artifactRegistryV2'],
        ),
      );

      await expectLater(
        compatibility.require(capabilities: const ['pullSseV1']),
        throwsA(
          isA<DaemonCompatibilityException>()
              .having(
                (error) => error.missingCapabilities,
                'missingCapabilities',
                const ['pullSseV1'],
              )
              .having(
                (error) => error.toString(),
                'message',
                contains('pullSseV1'),
              ),
        ),
      );
    });

    test('accepts daemon API 2 with every required capability', () async {
      final compatibility = DaemonCompatibility(
        _VersionDaemonClient(
          apiVersion: 2,
          capabilities: const [
            'artifactRegistryV2',
            'pullSseV1',
            'toolMaterializationV1',
          ],
        ),
      );

      await compatibility.require(
        capabilities: const ['artifactRegistryV2', 'pullSseV1'],
      );
    });
  });
}

class _VersionDaemonClient implements DaemonClient {
  final int apiVersion;
  final List<String> capabilities;

  _VersionDaemonClient({
    required this.apiVersion,
    this.capabilities = const [],
  });

  @override
  Future<VersionDto> getVersion() async => VersionDto(
    name: 'OpenTool Daemon',
    version: apiVersion >= 2 ? '0.5.0' : '0.3.0',
    apiVersion: apiVersion,
    capabilities: capabilities,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
