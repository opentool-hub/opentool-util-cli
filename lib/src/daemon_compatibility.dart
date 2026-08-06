import 'package:opentool_daemon/opentool_daemon_client.dart';

class DaemonCompatibilityException implements Exception {
  final int apiVersion;
  final String daemonVersion;
  final List<String> missingCapabilities;

  const DaemonCompatibilityException({
    required this.apiVersion,
    required this.daemonVersion,
    this.missingCapabilities = const [],
  });

  @override
  String toString() {
    if (apiVersion < DaemonCompatibility.minimumApiVersion) {
      return 'OpenTool CLI requires daemon API version '
          '${DaemonCompatibility.minimumApiVersion} or newer; daemon '
          '$daemonVersion reports API version $apiVersion.';
    }
    return 'OpenTool daemon $daemonVersion is missing required capabilities: '
        '${missingCapabilities.join(', ')}.';
  }
}

class DaemonCompatibility {
  static const int minimumApiVersion = 2;

  final DaemonClient daemonClient;

  const DaemonCompatibility(this.daemonClient);

  Future<void> require({Iterable<String> capabilities = const []}) async {
    final version = await daemonClient.getVersion();
    final required = capabilities.toSet();
    final available = version.capabilities.toSet();
    final missing = required.difference(available).toList()..sort();

    if (version.apiVersion < minimumApiVersion || missing.isNotEmpty) {
      throw DaemonCompatibilityException(
        apiVersion: version.apiVersion,
        daemonVersion: version.version,
        missingCapabilities: missing,
      );
    }
  }
}
