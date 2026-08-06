import 'dart:convert';

import 'package:dio/dio.dart';

String formatDaemonError(Object error) {
  if (error is! DioException) return error.toString();

  final status = error.response?.statusCode;
  dynamic body = error.response?.data;
  if (body is String) {
    try {
      body = jsonDecode(body);
    } on FormatException {
      // Keep the original body for the fallback below.
    }
  }

  if (body is Map) {
    final envelope = body['error'];
    if (envelope is Map) {
      final code = envelope['code']?.toString().trim();
      final message = envelope['message']?.toString().trim();
      if (code != null &&
          code.isNotEmpty &&
          message != null &&
          message.isNotEmpty) {
        return 'HTTP ${status ?? '?'} [$code] $message';
      }
    }
  }

  final fallback = body?.toString().trim();
  return 'HTTP ${status ?? '?'} '
      '${fallback == null || fallback.isEmpty ? error.message ?? 'Daemon request failed' : fallback}';
}
