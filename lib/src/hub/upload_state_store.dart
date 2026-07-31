import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'hub_error.dart';

class UploadStateStore {
  final File file;
  final Random random;

  UploadStateStore(this.file, {Random? random})
    : random = random ?? Random.secure();

  Map<String, dynamic> _read() {
    if (!file.existsSync()) return {};
    try {
      final value = jsonDecode(file.readAsStringSync());
      if (value is Map<String, dynamic>) return value;
    } catch (_) {
      // Handled below.
    }
    throw const HubException(
      'UPLOAD_STATE_INVALID',
      'Upload operation state is not valid JSON',
    );
  }

  String getOrCreate(String stateKey) {
    final states = _read();
    final existing = states[stateKey];
    if (existing is String && existing.length >= 8 && existing.length <= 128) {
      return existing;
    }
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    final key = 'ots_${base64Url.encode(bytes).replaceAll('=', '')}';
    states[stateKey] = key;
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(states)}\n',
      flush: true,
    );
    return key;
  }
}
