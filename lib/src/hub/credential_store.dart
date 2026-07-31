import 'dart:convert';
import 'dart:io';

import 'hub_error.dart';
import 'registry.dart';

class HubCredential {
  final String accessToken;
  final DateTime expiresAt;

  const HubCredential(this.accessToken, this.expiresAt);

  bool get isExpired => !expiresAt.isAfter(DateTime.now().toUtc());

  Map<String, Object?> toJson() => {
    'accessToken': accessToken,
    'expiresAt': expiresAt.toUtc().toIso8601String(),
  };

  static HubCredential fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['accessToken'] is! String ||
        value['expiresAt'] is! String) {
      throw const HubException(
        'CREDENTIAL_INVALID',
        'Stored Hub credential is invalid',
      );
    }
    final expiresAt = DateTime.tryParse(value['expiresAt'] as String);
    if (expiresAt == null) {
      throw const HubException(
        'CREDENTIAL_INVALID',
        'Stored Hub credential expiry is invalid',
      );
    }
    return HubCredential(value['accessToken'] as String, expiresAt.toUtc());
  }
}

abstract interface class CredentialStore {
  Future<HubCredential?> read(String registry);
  Future<void> write(String registry, HubCredential credential);
  Future<void> delete(String registry);
}

class MemoryCredentialStore implements CredentialStore {
  final Map<String, HubCredential> values = {};

  @override
  Future<HubCredential?> read(String registry) async => values[registry];

  @override
  Future<void> write(String registry, HubCredential credential) async {
    values[registry] = credential;
  }

  @override
  Future<void> delete(String registry) async {
    values.remove(registry);
  }
}

class FileCredentialStore implements CredentialStore {
  final File file;
  final void Function(String warning)? onWarning;
  bool _warned = false;

  FileCredentialStore(this.file, {this.onWarning});

  void _warning() {
    if (_warned) return;
    _warned = true;
    onWarning?.call(
      'Warning: system credential storage is unavailable; using '
      '${file.path} with user-only permissions.',
    );
  }

  Map<String, dynamic> _readAll() {
    if (!file.existsSync()) return {};
    if (!Platform.isWindows) {
      final mode = file.statSync().mode & 0x1ff;
      if (mode & 0x3f != 0) {
        throw const HubException(
          'CREDENTIAL_PERMISSIONS',
          'Credential file permissions are too broad; expected 0600',
        );
      }
    }
    try {
      final value = jsonDecode(file.readAsStringSync());
      if (value is Map<String, dynamic>) return value;
    } catch (_) {
      // Handled below.
    }
    throw const HubException(
      'CREDENTIAL_INVALID',
      'Credential file is not valid JSON',
    );
  }

  void _writeAll(Map<String, dynamic> values) {
    _warning();
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(values)}\n',
      flush: true,
    );
    if (!Platform.isWindows) {
      Process.runSync('chmod', ['600', file.path]);
    }
  }

  @override
  Future<HubCredential?> read(String registry) async {
    final value = _readAll()[normalizeRegistry(registry)];
    return value == null ? null : HubCredential.fromJson(value);
  }

  @override
  Future<void> write(String registry, HubCredential credential) async {
    final values = _readAll();
    values[normalizeRegistry(registry)] = credential.toJson();
    _writeAll(values);
  }

  @override
  Future<void> delete(String registry) async {
    final values = _readAll();
    if (values.remove(normalizeRegistry(registry)) != null) {
      _writeAll(values);
    }
  }
}

class SystemCredentialStore implements CredentialStore {
  static const _service = 'com.opentool.cli';
  final FileCredentialStore fallback;
  final bool preferSystem;

  SystemCredentialStore(
    HubConfigStore config, {
    void Function(String)? onWarning,
    this.preferSystem = true,
  }) : fallback = FileCredentialStore(
         config.credentialFile,
         onWarning: onWarning,
       );

  Future<String?> _systemRead(String registry) async {
    if (!preferSystem) return null;
    try {
      if (Platform.isMacOS) {
        final result = await Process.run('security', [
          'find-generic-password',
          '-s',
          _service,
          '-a',
          registry,
          '-w',
        ]);
        return result.exitCode == 0 ? (result.stdout as String).trim() : null;
      }
      if (Platform.isLinux) {
        final result = await Process.run('secret-tool', [
          'lookup',
          'service',
          _service,
          'registry',
          registry,
        ]);
        return result.exitCode == 0 ? (result.stdout as String).trim() : null;
      }
    } on ProcessException {
      return null;
    }
    return null;
  }

  @override
  Future<HubCredential?> read(String registry) async {
    final normalized = normalizeRegistry(registry);
    final value = await _systemRead(normalized);
    if (value != null && value.isNotEmpty) {
      try {
        return HubCredential.fromJson(jsonDecode(value));
      } catch (_) {
        throw const HubException(
          'CREDENTIAL_INVALID',
          'Credential in the system credential store is invalid',
        );
      }
    }
    return fallback.read(normalized);
  }

  @override
  Future<void> write(String registry, HubCredential credential) async {
    final normalized = normalizeRegistry(registry);
    if (preferSystem) {
      try {
        if (Platform.isMacOS) {
          final result = await Process.run('security', [
            'add-generic-password',
            '-U',
            '-s',
            _service,
            '-a',
            normalized,
            '-w',
            jsonEncode(credential.toJson()),
          ]);
          if (result.exitCode == 0) return;
        } else if (Platform.isLinux) {
          final process = await Process.start('secret-tool', [
            'store',
            '--label=OpenTool CLI',
            'service',
            _service,
            'registry',
            normalized,
          ]);
          process.stdin.write(jsonEncode(credential.toJson()));
          await process.stdin.close();
          if (await process.exitCode == 0) return;
        }
      } on ProcessException {
        // Fall back to the user-only credential file.
      }
    }
    await fallback.write(normalized, credential);
  }

  @override
  Future<void> delete(String registry) async {
    final normalized = normalizeRegistry(registry);
    if (preferSystem) {
      try {
        if (Platform.isMacOS) {
          await Process.run('security', [
            'delete-generic-password',
            '-s',
            _service,
            '-a',
            normalized,
          ]);
        } else if (Platform.isLinux) {
          await Process.run('secret-tool', [
            'clear',
            'service',
            _service,
            'registry',
            normalized,
          ]);
        }
      } on ProcessException {
        // A missing system store is equivalent to no system credential.
      }
    }
    await fallback.delete(normalized);
  }
}
