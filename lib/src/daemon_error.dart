import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:opentool_daemon/opentool_daemon_client.dart';

String formatDaemonError(Object error) {
  if (error is DaemonApiException) {
    final status = error.statusCode == null ? '' : 'HTTP ${error.statusCode} ';
    return _formatStructuredDaemonError(
      status: status,
      code: error.code,
      message: error.message,
      details: error.details,
      requestId: error.requestId,
    );
  }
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
        return _formatStructuredDaemonError(
          status: 'HTTP ${status ?? '?'} ',
          code: code,
          message: message,
          details: envelope['details'],
          requestId: envelope['requestId']?.toString().trim(),
        );
      }
    }
  }

  final fallback = body?.toString().trim();
  return 'HTTP ${status ?? '?'} '
      '${fallback == null || fallback.isEmpty ? error.message ?? 'Daemon request failed' : fallback}';
}

String _formatStructuredDaemonError({
  required String status,
  required String code,
  required String message,
  Object? details,
  String? requestId,
}) {
  final summary = '$status[$code] $message';
  final lines = <String>[summary];
  if (requestId != null && requestId.isNotEmpty) {
    lines.add('Request ID: $requestId');
  }
  if (details is! Map) return lines.join('\n');
  if (details['rpcCode'] != null)
    lines.add('Tool RPC code: ${details['rpcCode']}');

  final command = details['command']?.toString().trim();
  if (command != null && command.isNotEmpty) lines.add('Command: $command');
  final commandExitCode = details['exitCode'];
  if (commandExitCode != null) lines.add('Exit code: $commandExitCode');
  final commandStderr = details['stderr']?.toString().trim();
  if (commandStderr != null && commandStderr.isNotEmpty) {
    lines.add('stderr:\n$commandStderr');
  }
  final commandStdout = details['stdout']?.toString().trim();
  if (commandStdout != null && commandStdout.isNotEmpty) {
    lines.add('stdout:\n$commandStdout');
  }
  if (code != 'BUILD_COMMAND_FAILED') {
    final path = details['path']?.toString().trim();
    if (path != null && path.isNotEmpty) lines.add('Path: $path');
    final host = details['host']?.toString().trim();
    final port = details['port'];
    if (host != null && host.isNotEmpty) {
      lines.add('Endpoint: $host${port == null ? '' : ':$port'}');
    }
    final pids = details['pids'];
    if (pids is Iterable && pids.isNotEmpty) {
      lines.add('Listening PIDs: ${pids.join(', ')}');
    }
  }
  return lines.join('\n');
}
