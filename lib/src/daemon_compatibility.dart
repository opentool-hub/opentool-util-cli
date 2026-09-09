import 'package:opentool_daemon/opentool_daemon_client.dart';

class DaemonCompatibilityReport {
  final bool compatible;
  final int minimumApiVersion;
  final List<String> requiredCapabilities;
  final List<String> missingCapabilities;

  const DaemonCompatibilityReport({
    required this.compatible,
    required this.minimumApiVersion,
    required this.requiredCapabilities,
    required this.missingCapabilities,
  });

  Map<String, dynamic> toJson() => {
    'compatible': compatible,
    'minimumApiVersion': minimumApiVersion,
    'requiredCapabilities': requiredCapabilities,
    'missingCapabilities': missingCapabilities,
  };
}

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
  static const List<String> allRequiredCapabilities = [
    'artifactRegistryV2',
    'buildSseTerminalV1',
    'pullSseV1',
    'startToolTerminalV1',
    'toolMaterializationV1',
  ];

  final DaemonClient daemonClient;

  const DaemonCompatibility(this.daemonClient);

  static DaemonCompatibilityReport evaluate(
    VersionDto version, {
    Iterable<String> capabilities = const [],
  }) {
    final required = capabilities.toSet();
    final missing = required.difference(version.capabilities.toSet()).toList()
      ..sort();
    final requiredCapabilities = required.toList()..sort();

    return DaemonCompatibilityReport(
      compatible: version.apiVersion >= minimumApiVersion && missing.isEmpty,
      minimumApiVersion: minimumApiVersion,
      requiredCapabilities: requiredCapabilities,
      missingCapabilities: missing,
    );
  }

  Future<void> require({Iterable<String> capabilities = const []}) async {
    final version = await daemonClient.getVersion();
    final report = evaluate(version, capabilities: capabilities);

    if (!report.compatible) {
      throw DaemonCompatibilityException(
        apiVersion: version.apiVersion,
        daemonVersion: version.version,
        missingCapabilities: report.missingCapabilities,
      );
    }
  }
}
