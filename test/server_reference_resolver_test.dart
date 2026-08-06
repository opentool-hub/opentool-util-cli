import 'package:opentool_cli/src/server_reference_resolver.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';
import 'package:test/test.dart';

void main() {
  group('ServerReferenceResolver', () {
    final servers = [
      _server(
        id: 'srv-1',
        namespace: 'litevar',
        name: 'demo',
        version: '1.0.0',
      ),
      _server(
        id: 'srv-2',
        namespace: 'other/team',
        name: 'demo',
        version: '1.0.0',
      ),
      _server(
        id: 'srv-3',
        namespace: 'local',
        name: 'unique',
        version: 'latest',
      ),
    ];

    test('resolves an exact Server ID', () {
      final result = ServerReferenceResolver.resolve(servers, 'srv-2');

      expect(result.serverId, 'srv-2');
      expect(result.error, isNull);
    });

    test('resolves an exact namespace/name:version reference', () {
      final result = ServerReferenceResolver.resolve(
        servers,
        'other/team/demo:1.0.0',
      );

      expect(result.serverId, 'srv-2');
      expect(result.error, isNull);
    });

    test('resolves a unique short name with the latest default', () {
      final result = ServerReferenceResolver.resolve(servers, 'unique');

      expect(result.serverId, 'srv-3');
      expect(result.error, isNull);
    });

    test('requires a version for a namespace-qualified reference', () {
      final result = ServerReferenceResolver.resolve(servers, 'local/unique');

      expect(result.serverId, isNull);
      expect(result.error, contains('must include an explicit version'));
    });

    test('rejects an ambiguous short reference', () {
      final result = ServerReferenceResolver.resolve(servers, 'demo:1.0.0');

      expect(result.serverId, isNull);
      expect(result.error, contains('Ambiguous Server reference'));
      expect(result.error, contains('litevar/demo:1.0.0'));
      expect(result.error, contains('other/team/demo:1.0.0'));
    });

    test('reports when no Server matches', () {
      final result = ServerReferenceResolver.resolve(servers, 'missing:2.0.0');

      expect(result.serverId, isNull);
      expect(result.error, contains('No Server found'));
    });
  });
}

OpenToolServerDto _server({
  required String id,
  required String namespace,
  required String name,
  required String version,
}) => OpenToolServerDto(
  id: id,
  alias: name,
  registry: 'local',
  namespace: namespace,
  name: name,
  version: version,
);
