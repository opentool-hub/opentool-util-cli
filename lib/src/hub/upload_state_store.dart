import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'hub_error.dart';

class AppendOperationState {
  final String batchKey;
  final String operationId;

  const AppendOperationState({
    required this.batchKey,
    required this.operationId,
  });
}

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
    _write(states);
    return key;
  }

  AppendOperationState? readAppendOperation(String scopeKey) {
    final value = _read()['append:$scopeKey'];
    if (value is! Map<String, dynamic>) return null;
    final batchKey = value['batchKey'];
    final operationId = value['operationId'];
    if (batchKey is! String || operationId is! String || operationId.isEmpty) {
      return null;
    }
    return AppendOperationState(batchKey: batchKey, operationId: operationId);
  }

  void saveAppendOperation(
    String scopeKey, {
    required String batchKey,
    required String operationId,
  }) {
    final states = _read();
    states['append:$scopeKey'] = {
      'batchKey': batchKey,
      'operationId': operationId,
    };
    _write(states);
  }

  void clearAppendOperation(String scopeKey, {String? batchKey}) {
    final states = _read();
    states.remove('append:$scopeKey');
    if (batchKey != null) states.remove(batchKey);
    _write(states);
  }

  void _write(Map<String, dynamic> states) {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(states)}\n',
      flush: true,
    );
  }
}
