import 'package:opentool_daemon/opentool_daemon_client.dart';

class ServerReferenceResolution {
  final String? serverId;
  final String? error;

  const ServerReferenceResolution._({this.serverId, this.error});

  const ServerReferenceResolution.resolved(String serverId)
    : this._(serverId: serverId);

  const ServerReferenceResolution.failed(String error) : this._(error: error);
}

class ServerReferenceResolver {
  static ServerReferenceResolution resolve(
    List<OpenToolServerDto> servers,
    String input,
  ) {
    final reference = input.trim();
    final idMatches = servers
        .where((server) => server.id == reference)
        .toList();
    if (idMatches.isNotEmpty) {
      return ServerReferenceResolution.resolved(idMatches.first.id);
    }

    final colon = reference.lastIndexOf(':');
    final identity = colon >= 0 ? reference.substring(0, colon) : reference;
    final version = colon >= 0 ? reference.substring(colon + 1) : 'latest';
    final slash = identity.lastIndexOf('/');

    if (slash >= 0 && (colon < 0 || version.isEmpty)) {
      return ServerReferenceResolution.failed(
        'Namespace-qualified Server reference "$reference" must include an explicit version: namespace/name:version.',
      );
    }

    final List<OpenToolServerDto> matches;
    if (slash >= 0) {
      final namespace = identity.substring(0, slash);
      final name = identity.substring(slash + 1);
      matches = servers
          .where(
            (server) =>
                server.namespace == namespace &&
                server.name == name &&
                server.version == version,
          )
          .toList();
    } else {
      matches = servers
          .where(
            (server) => server.name == identity && server.version == version,
          )
          .toList();
    }

    if (matches.length == 1) {
      return ServerReferenceResolution.resolved(matches.single.id);
    }
    if (matches.isEmpty) {
      return ServerReferenceResolution.failed(
        'No Server found for "$reference". Use "opentool server ls" to list available Servers.',
      );
    }

    final candidates = matches
        .map(
          (server) =>
              '${server.namespace}/${server.name}:${server.version} (${server.id})',
        )
        .join(', ');
    return ServerReferenceResolution.failed(
      'Ambiguous Server reference "$reference". Use a Server ID or exact namespace/name:version: $candidates',
    );
  }
}
