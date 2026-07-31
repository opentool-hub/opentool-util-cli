import 'dart:convert';
import 'dart:io';

import 'hub_error.dart';

const officialRegistry = 'https://www.opentool-hub.com';

String normalizeRegistry(String value) {
  final trimmed = value.trim();
  final uri = Uri.tryParse(trimmed);
  if (uri == null ||
      !uri.hasScheme ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      (uri.path.isNotEmpty && uri.path != '/')) {
    throw const HubException(
      'INVALID_REGISTRY',
      'Registry must be an origin URL without credentials, path, query, or fragment',
    );
  }
  final scheme = uri.scheme.toLowerCase();
  final host = uri.host.toLowerCase();
  final loopback =
      host == 'localhost' ||
      host == '127.0.0.1' ||
      host == '::1' ||
      host.endsWith('.localhost');
  if (scheme != 'https' && !(scheme == 'http' && loopback)) {
    throw const HubException(
      'INVALID_REGISTRY',
      'Registry must use HTTPS; HTTP is allowed only for loopback development',
    );
  }
  final normalized = Uri(
    scheme: scheme,
    host: host,
    port: uri.hasPort ? uri.port : null,
  );
  return normalized.toString().replaceFirst(RegExp(r'/$'), '');
}

class HubConfigStore {
  final Directory directory;

  HubConfigStore(this.directory);

  factory HubConfigStore.system({Map<String, String>? environment}) {
    final env = environment ?? Platform.environment;
    final override = env['OPENTOOL_CONFIG_DIR'];
    if (override != null && override.trim().isNotEmpty) {
      return HubConfigStore(Directory(override));
    }
    if (Platform.isWindows) {
      final appData = env['APPDATA'];
      if (appData == null || appData.isEmpty) {
        throw const HubException(
          'CONFIG_UNAVAILABLE',
          'APPDATA is unavailable',
        );
      }
      return HubConfigStore(
        Directory('$appData${Platform.pathSeparator}OpenTool'),
      );
    }
    final home = env['HOME'];
    if (home == null || home.isEmpty) {
      throw const HubException('CONFIG_UNAVAILABLE', 'HOME is unavailable');
    }
    return HubConfigStore(
      Directory(
        '$home${Platform.pathSeparator}.config${Platform.pathSeparator}opentool',
      ),
    );
  }

  File get configFile =>
      File('${directory.path}${Platform.pathSeparator}config.json');

  File get credentialFile =>
      File('${directory.path}${Platform.pathSeparator}credentials.json');

  File get uploadStateFile =>
      File('${directory.path}${Platform.pathSeparator}upload-state.json');

  String? readCurrentRegistry() {
    if (!configFile.existsSync()) return null;
    try {
      final value = jsonDecode(configFile.readAsStringSync());
      if (value is Map<String, dynamic> && value['currentRegistry'] is String) {
        return normalizeRegistry(value['currentRegistry'] as String);
      }
    } catch (_) {
      throw const HubException(
        'CONFIG_INVALID',
        'OpenTool user config is not valid JSON',
      );
    }
    return null;
  }

  void writeCurrentRegistry(String registry) {
    directory.createSync(recursive: true);
    final normalized = normalizeRegistry(registry);
    configFile.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert({'schemaVersion': 1, 'currentRegistry': normalized})}\n',
      flush: true,
    );
  }
}

class RegistryResolver {
  final HubConfigStore config;
  final Map<String, String> environment;

  RegistryResolver(this.config, {Map<String, String>? environment})
    : environment = environment ?? Platform.environment;

  String resolve({String? positional, String? option}) {
    final explicit = option?.trim().isNotEmpty == true ? option : positional;
    if (explicit != null && explicit.trim().isNotEmpty) {
      return normalizeRegistry(explicit);
    }
    final fromEnvironment = environment['OPENTOOL_REGISTRY'];
    if (fromEnvironment != null && fromEnvironment.trim().isNotEmpty) {
      return normalizeRegistry(fromEnvironment);
    }
    return config.readCurrentRegistry() ?? officialRegistry;
  }
}
